begin;

-- Keep the original label separate from the resolved catalogue row. A retry
-- must not re-run a library choice or mutate the immutable stock snapshot.
create table private.inventory_add_intents (
    operation_id uuid primary key references public.inventory_operations(id) on delete cascade,
    request jsonb not null
);
alter table private.inventory_add_intents enable row level security;
revoke all on private.inventory_add_intents from public, anon, authenticated, powersync_role;

create function private.bottle_label_key(p_value text)
returns text language sql immutable set search_path = '' as $$
    select regexp_replace(private.normalize_wine_reference_text(p_value),
        '\m(1c|1er cru|1ercru|1 cru)\M', 'premier cru', 'g');
$$;
revoke all on function private.bottle_label_key(text) from public, anon, authenticated;

create function private.bottle_context_agrees(p_known text, p_supplied text)
returns boolean language sql immutable set search_path = '' as $$
    select private.bottle_label_key(p_known) = '' or private.bottle_label_key(p_supplied) = ''
        or private.bottle_label_key(p_known) = private.bottle_label_key(p_supplied);
$$;
revoke all on function private.bottle_context_agrees(text,text) from public, anon, authenticated;

-- Called under the household lock for single entries and spreadsheet rows,
-- including catalogue-only rows. A supplied ID is evidence, never authority.
create function private.resolve_bottle_for_add(
    p_household_id uuid, p_requested_wine_id uuid, p_producer text, p_cuvee text,
    p_vintage integer, p_color text, p_appellation text, p_area text, p_format_ml integer,
    p_deferred boolean
) returns uuid language plpgsql set search_path = '' as $$
declare
    v_producer text := regexp_replace(btrim(coalesce(p_producer, '')), '[[:space:]]+', ' ', 'g');
    v_cuvee text := regexp_replace(btrim(coalesce(p_cuvee, '')), '[[:space:]]+', ' ', 'g');
    v_color text := private.normalized_wine_merge_text(p_color);
    v_matches uuid[];
    v_requested boolean;
begin
    if p_requested_wine_id is null or private.bottle_label_key(v_producer) = ''
       or private.bottle_label_key(v_cuvee) = '' or v_color = ''
       or p_format_ml is null or p_format_ml <= 0
       or (p_vintage is not null and p_vintage not between 1800 and 2200) then
        raise exception using errcode = '22023', message = 'Invalid bottle identity';
    end if;
    perform pg_advisory_xact_lock(hashtextextended(
        p_household_id::text || '|' || lower(v_producer) || '|' || lower(v_cuvee)
        || '|' || coalesce(p_vintage::text, 'NV') || '|' || v_color || '|' || p_format_ml::text, 0));

    select exists(select 1 from public.wines where id = p_requested_wine_id) into v_requested;
    if p_deferred and v_requested then
        raise exception using errcode = '22023', message = 'An unresolved label needs a separate private reference';
    end if;
    if not p_deferred then
        select array_agg(candidate.id) into v_matches from (
            select w.id from public.wines w
            where w.household_id = p_household_id and w.merged_into_wine_id is null
              and (not v_requested or w.id = p_requested_wine_id)
              and w.vintage is not distinct from p_vintage and w.format_ml = p_format_ml
              and private.normalized_wine_merge_text(w.color) = v_color
              and private.bottle_label_key(w.producer) = private.bottle_label_key(v_producer)
              and private.bottle_label_key(w.cuvee) = private.bottle_label_key(v_cuvee)
              and private.bottle_context_agrees(w.appellation, p_appellation)
              and private.bottle_context_agrees(w.area, p_area)
            order by w.id limit 2 for update
        ) candidate;
        if cardinality(v_matches) > 1 then
            raise exception using errcode = '22023', message = 'Wine identity is ambiguous; select an existing catalog wine explicitly';
        elsif cardinality(v_matches) = 1 then
            return v_matches[1];
        elsif v_requested then
            raise exception using errcode = '22023', message = 'Requested wine id does not match the supplied wine identity';
        end if;
    end if;
    insert into public.wines(id, household_id, producer, cuvee, vintage, color, appellation, area, format_ml)
    values (p_requested_wine_id, p_household_id, v_producer, v_cuvee, p_vintage, v_color,
        nullif(regexp_replace(btrim(p_appellation), '[[:space:]]+', ' ', 'g'), ''),
        nullif(regexp_replace(btrim(p_area), '[[:space:]]+', ' ', 'g'), ''), p_format_ml);
    return p_requested_wine_id;
end;
$$;
revoke all on function private.resolve_bottle_for_add(uuid,uuid,text,text,integer,text,text,text,integer,boolean)
from public, anon, authenticated;

create or replace function private.resolve_csv_catalog_wine(
    p_household_id uuid, p_requested_wine_id uuid, p_producer text, p_cuvee text,
    p_vintage integer, p_color text, p_appellation text, p_area text, p_format_ml integer
) returns uuid language sql set search_path = '' as $$
    select private.resolve_bottle_for_add(p_household_id,p_requested_wine_id,p_producer,p_cuvee,
        p_vintage,p_color,p_appellation,p_area,p_format_ml,false);
$$;

create function public.apply_contextual_inventory_add(
    p_operation_id uuid, p_household_id uuid, p_device_id uuid, p_requested_wine_id uuid,
    p_wine_producer text, p_wine_cuvee text, p_wine_vintage integer, p_wine_color text,
    p_wine_appellation text, p_wine_area text, p_wine_format_ml integer, p_destination_location_id uuid,
    p_quantity integer, p_created_at_client timestamptz, p_selection jsonb
) returns table(operation_id uuid, operation_status text, operation_error_code text, operation_error_message text)
language plpgsql security definer set search_path = '' as $$
declare
    v_id uuid;
    v_old public.inventory_operations%rowtype;
    v_intent jsonb;
    v_prior jsonb;
    v_wine public.wines%rowtype;
    v_deferred boolean := p_selection is not distinct from '{"deferred":true}'::jsonb;
    v_requested uuid := p_requested_wine_id;
begin
    perform pg_advisory_xact_lock(hashtextextended(p_household_id::text, 0));
    perform pg_advisory_xact_lock(hashtextextended(p_operation_id::text, 0));
    if private.inventory_upload_was_stopped(p_operation_id, p_household_id, p_device_id) then
        return query select p_operation_id, 'REJECTED'::text, 'USER_CANCELLED'::text, 'The originating user stopped this request before acceptance'::text;
        return;
    end if;
    perform private.require_household_owner(p_household_id);
    if not exists (select 1 from public.devices d where d.id = p_device_id
       and d.household_id = p_household_id and d.user_id = auth.uid()) then
        raise exception using errcode = '42501', message = 'Device is not registered for this user and household';
    end if;
    if p_selection is not null and not v_deferred and (
        jsonb_typeof(p_selection) <> 'object' or octet_length(p_selection::text) > 1024
        or not (p_selection ?& array['product_id','version'])
        or p_selection - array['product_id','version','non_vintage'] <> '{}'::jsonb
        or (p_selection ? 'non_vintage' and (p_wine_vintage is not null or
              p_selection->'non_vintage' is distinct from 'true'::jsonb))
        or jsonb_typeof(p_selection->'product_id') <> 'string'
        or p_selection->>'product_id' !~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
        or jsonb_typeof(p_selection->'version') <> 'string'
    ) then
        raise exception using errcode = '22023', message = 'Invalid library selection';
    end if;
    v_intent := jsonb_build_array(p_requested_wine_id,p_wine_producer,p_wine_cuvee,p_wine_vintage,
        p_wine_color,p_wine_appellation,p_wine_area,p_wine_format_ml,p_selection);
    select * into v_old from public.inventory_operations where id = p_operation_id;
    if found then
        select i.request into v_prior from private.inventory_add_intents i where i.operation_id = p_operation_id;
        -- Older receipts have no original-label record. Check their canonical
        -- snapshot without re-resolving against today's possibly edited wine.
        if (v_prior is not null and v_prior is distinct from v_intent)
           or (v_prior is null and (
               p_selection is not null or v_old.wine_producer is null
               or private.bottle_label_key(v_old.wine_producer) <> private.bottle_label_key(p_wine_producer)
               or private.bottle_label_key(v_old.wine_cuvee) <> private.bottle_label_key(p_wine_cuvee)
               or v_old.wine_vintage is distinct from p_wine_vintage
               or v_old.wine_color is distinct from private.normalized_wine_merge_text(p_wine_color)
               or v_old.wine_format_ml is distinct from p_wine_format_ml
               or not private.bottle_context_agrees(v_old.wine_appellation,p_wine_appellation)
               or not private.bottle_context_agrees(v_old.wine_area,p_wine_area)
           )) then
            raise exception using errcode = '22023', message = 'operation_id was reused with a different payload';
        end if;
        v_id := v_old.wine_id;
    else
        if not exists (select 1 from public.locations where id = p_destination_location_id and household_id = p_household_id) then
            raise exception using errcode = '22023', message = 'Destination location does not belong to the household';
        end if;
        -- Never pour a stale offline selection into an existing homonym, nor
        -- mark that older wine as deferred. Preserve the original request in
        -- the receipt, and store the actual purchase on a private label.
        if p_selection ? 'product_id' and not exists (
            select 1 from private.library_products(p_household_id,(p_selection->>'product_id')::uuid) p
            where p.version=p_selection->>'version'
        ) then
            if exists (select 1 from public.wines where id=v_requested) then
                -- Still reject a forged or contradictory existing reference.
                perform private.resolve_bottle_for_add(p_household_id,v_requested,p_wine_producer,p_wine_cuvee,
                    p_wine_vintage,p_wine_color,p_wine_appellation,p_wine_area,p_wine_format_ml,false);
                v_requested := gen_random_uuid();
            end if;
            v_deferred := true;
            p_selection := '{"deferred":true}'::jsonb;
        end if;
        v_id := private.resolve_bottle_for_add(p_household_id,v_requested,p_wine_producer,p_wine_cuvee,
            p_wine_vintage,p_wine_color,p_wine_appellation,p_wine_area,p_wine_format_ml,v_deferred);
        -- The spelling and geography of a homonym can agree while the
        -- selected canonical product conflicts with a prior private choice.
        if p_selection ? 'product_id' and exists (
            select 1 from public.wines w where w.id=v_id and w.wine_reference_id is not null
            and (case when w.wine_reference_type='product' then w.wine_reference_id
                 else private.library_linked_product(w.id) end)::text is distinct from p_selection->>'product_id'
        ) then
            raise exception using errcode='22023', message='The requested wine is linked to a different product';
        end if;
    end if;
    -- The stock journal still owns authorisation, idempotency, destination,
    -- quantity, device revocation and the definitive acceptance status.
    return query select * from public.apply_inventory_operation(p_operation_id,p_household_id,p_device_id,
        'ADD',v_id,null,p_destination_location_id,p_quantity,p_created_at_client,null);
    if v_old.id is not null then return; end if;
    select * into strict v_wine from public.wines where id = v_id;
    update public.inventory_operations
    set wine_producer = v_wine.producer, wine_cuvee = v_wine.cuvee, wine_vintage = v_wine.vintage,
        wine_color = v_wine.color, wine_appellation = v_wine.appellation, wine_area = v_wine.area,
        wine_format_ml = v_wine.format_ml
    where id = p_operation_id;
    insert into private.inventory_add_intents(operation_id, request) values (p_operation_id,v_intent);
    if p_selection is not null and exists (
        select 1 from public.inventory_operations where id = p_operation_id and status = 'ACCEPTED'
    ) then
        perform private.link_library_add(v_id, p_selection);
    end if;
end;
$$;
revoke all on function public.apply_contextual_inventory_add(uuid,uuid,uuid,uuid,text,text,integer,text,text,text,integer,uuid,integer,timestamptz,jsonb)
from public, anon, authenticated;
grant execute on function public.apply_contextual_inventory_add(uuid,uuid,uuid,uuid,text,text,integer,text,text,text,integer,uuid,integer,timestamptz,jsonb)
to authenticated;

-- Preserve both older PostgREST signatures, including the 75 cl wrapper,
-- and the atomic spreadsheet commit path that calls this overload.
create or replace function public.apply_add_inventory_operation(
    p_operation_id uuid, p_household_id uuid, p_device_id uuid, p_requested_wine_id uuid,
    p_wine_producer text, p_wine_cuvee text, p_wine_vintage integer, p_wine_color text,
    p_wine_appellation text, p_wine_area text, p_wine_format_ml integer, p_destination_location_id uuid,
    p_quantity integer default 1, p_created_at_client timestamptz default now()
) returns table(operation_id uuid, operation_status text, operation_error_code text, operation_error_message text)
language sql security definer set search_path = '' as $$
    select * from public.apply_contextual_inventory_add(p_operation_id,p_household_id,p_device_id,
        p_requested_wine_id,p_wine_producer,p_wine_cuvee,p_wine_vintage,p_wine_color,p_wine_appellation,
        p_wine_area,p_wine_format_ml,p_destination_location_id,p_quantity,p_created_at_client,null);
$$;

commit;
