begin;

-- A superseded version remains immutable. A curator may copy it to a new
-- draft, which must pass the normal review, preflight and impact checks before
-- publication. No old version is reactivated and no cellar is changed here.
create or replace function public.create_drinking_window_working_draft(p_base_version_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
    v_base public.drinking_window_reference_versions%rowtype;
    v_version_id uuid := pg_catalog.gen_random_uuid();
    v_version_number integer;
    v_group public.drinking_window_ageing_groups%rowtype;
    v_row public.drinking_window_reference_rows%rowtype;
    v_member public.drinking_window_ageing_group_memberships%rowtype;
    v_link public.drinking_window_reference_evidence%rowtype;
    v_new_id uuid;
    v_group_map jsonb := '{}'::jsonb;
    v_row_map jsonb := '{}'::jsonb;
    v_member_map jsonb := '{}'::jsonb;
begin
    perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
    lock table public.drinking_window_reference_versions in share row exclusive mode;
    select * into v_base from public.drinking_window_reference_versions
    where id = p_base_version_id and status in ('draft', 'active', 'superseded') for share;
    if not found then
        raise exception using errcode = '22023', message = 'Choose a draft, published or previous reference';
    end if;
    lock table public.drinking_window_ageing_groups,
        public.drinking_window_reference_rows,
        public.drinking_window_ageing_group_memberships,
        public.drinking_window_reference_evidence in share mode;
    select coalesce(pg_catalog.max(version_number), 0) + 1 into v_version_number
    from public.drinking_window_reference_versions;
    insert into public.drinking_window_reference_versions(id, version_number)
    values (v_version_id, v_version_number);
    for v_group in select * from public.drinking_window_ageing_groups
        where version_id = v_base.id order by id loop
        v_new_id := pg_catalog.gen_random_uuid();
        insert into public.drinking_window_ageing_groups (
            id, version_id, scope, region_id, wine_color, group_key,
            definition, producer_id, appellation_id
        ) values (
            v_new_id, v_version_id, v_group.scope, v_group.region_id,
            v_group.wine_color, v_group.group_key, v_group.definition,
            v_group.producer_id, v_group.appellation_id
        );
        v_group_map := v_group_map || pg_catalog.jsonb_build_object(v_group.id::text, v_new_id);
    end loop;
    for v_row in select * from public.drinking_window_reference_rows
        where version_id = v_base.id order by id loop
        v_new_id := pg_catalog.gen_random_uuid();
        insert into public.drinking_window_reference_rows (
            id, version_id, scope, producer_id, product_id, release_id,
            appellation_id, region_id, wine_color, vintage_year,
            ageing_group_id, all_at_scope, first_trial_year,
            best_start_year, best_end_year, rationale, format_ml
        ) values (
            v_new_id, v_version_id, v_row.scope, v_row.producer_id,
            v_row.product_id, v_row.release_id, v_row.appellation_id,
            v_row.region_id, v_row.wine_color, v_row.vintage_year,
            (v_group_map ->> v_row.ageing_group_id::text)::uuid,
            v_row.all_at_scope, v_row.first_trial_year, v_row.best_start_year,
            v_row.best_end_year, v_row.rationale, v_row.format_ml
        );
        v_row_map := v_row_map || pg_catalog.jsonb_build_object(v_row.id::text, v_new_id);
    end loop;
    for v_member in select * from public.drinking_window_ageing_group_memberships
        where version_id = v_base.id order by id loop
        v_new_id := pg_catalog.gen_random_uuid();
        insert into public.drinking_window_ageing_group_memberships (
            id, version_id, group_id, member_kind, member_place_id,
            member_product_id, member_release_id, first_vintage_year,
            last_vintage_year, rationale
        ) values (
            v_new_id, v_version_id,
            (v_group_map ->> v_member.group_id::text)::uuid,
            v_member.member_kind, v_member.member_place_id,
            v_member.member_product_id, v_member.member_release_id,
            v_member.first_vintage_year, v_member.last_vintage_year,
            v_member.rationale
        );
        v_member_map := v_member_map || pg_catalog.jsonb_build_object(v_member.id::text, v_new_id);
    end loop;
    for v_link in select * from public.drinking_window_reference_evidence
        where version_id = v_base.id order by id loop
        insert into public.drinking_window_reference_evidence (
            version_id, reference_row_id, ageing_group_id, membership_id,
            evidence_id, claim_part, evidence_role
        ) values (
            v_version_id,
            (v_row_map ->> v_link.reference_row_id::text)::uuid,
            (v_group_map ->> v_link.ageing_group_id::text)::uuid,
            (v_member_map ->> v_link.membership_id::text)::uuid,
            v_link.evidence_id, v_link.claim_part, v_link.evidence_role
        );
    end loop;
    return pg_catalog.jsonb_build_object('version_id', v_version_id,
        'version_number', v_version_number, 'base_version_id', v_base.id);
end;
$$;

create or replace function public.get_drinking_window_release_workspace()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
    perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
    return pg_catalog.jsonb_build_object(
        'can_publish', true,
        'versions', coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
            'version_id', v.id, 'version_number', v.version_number,
            'status', v.status, 'row_count', (select count(*) from public.drinking_window_reference_rows r
                where r.version_id = v.id),
            'latest_preflight', (select pg_catalog.jsonb_build_object(
                'issue_count', p.issue_count, 'content_sha256', p.content_sha256,
                'checked_at', p.checked_at)
                from private.drinking_window_publication_preflights p
                where p.version_id = v.id order by p.checked_at desc limit 1)
        ) order by v.version_number desc) from public.drinking_window_reference_versions v
        where v.status in ('draft', 'active', 'superseded')), '[]'::jsonb)
    );
end;
$$;

commit;
