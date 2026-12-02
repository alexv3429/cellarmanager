begin;

-- An identity decision refers to the existing shared graph. It does not
-- create a producer, a release, a cellar mapping or a drinking window.
create table private.common_library_profile_identity_decisions (
 id bigint generated always as identity primary key,
 exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
 identity_map jsonb not null,
 reason text not null check(length(pg_catalog.btrim(reason)) between 20 and 1000),
 reviewed_by uuid not null references public.enrichment_curator_eligibilities(user_id),
 reviewed_at timestamptz not null default now()
);
create index common_library_profile_identity_decisions_exchange_idx
 on private.common_library_profile_identity_decisions(exchange_id,id desc);
revoke all on private.common_library_profile_identity_decisions from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_profile_identity_decisions_immutable before update or delete
 on private.common_library_profile_identity_decisions for each row execute function private.reject_drinking_window_shadow_update();

-- Preserve the existing release-based mapping and its inheritance rules.
alter function public.get_reviewed_profile_identity_mappings(uuid) set schema private;
alter function private.get_reviewed_profile_identity_mappings(uuid) rename to get_release_based_profile_mappings;
revoke all on function private.get_release_based_profile_mappings(uuid) from public,anon,authenticated,powersync_role,service_role;

create function public.get_reviewed_profile_identity_mappings(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
 v_document jsonb; v_base jsonb; v_direct jsonb; v_inherited_producer text;
 v_producer text; v_count integer; v_inherited_cuvees jsonb; v_cuvees jsonb;
 v_key text; v_value text; v_conflicts text[]:='{}'::text[]; v_prior_conflicts text[]:='{}'::text[];
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 select document into v_document from private.drinking_window_profile_exchanges where id=p_id and profile_kind='producer';
 if not found then raise exception using errcode='22023', message='Choose an imported producer profile'; end if;
 v_base:=private.get_release_based_profile_mappings(p_id);
 select identity_map into v_direct from private.common_library_profile_identity_decisions where exchange_id=p_id order by id desc limit 1;
 if v_direct is null and coalesce(v_document#>>'{producer,id}','')<>'' and coalesce(v_document#>>'{producer,name}','')<>''
   and coalesce(v_document#>>'{producer,country}','')<>'' and coalesce(v_document#>>'{producer,region}','')<>'' then
   with latest as (
     select distinct on (d.exchange_id) d.exchange_id,d.identity_map,e.document
     from private.common_library_profile_identity_decisions d join private.drinking_window_profile_exchanges e on e.id=d.exchange_id
     where d.exchange_id<>p_id and e.profile_kind='producer'
       and e.document#>>'{producer,id}'=v_document#>>'{producer,id}'
       and e.document#>>'{producer,name}'=v_document#>>'{producer,name}'
       and e.document#>>'{producer,country}'=v_document#>>'{producer,country}'
       and e.document#>>'{producer,region}'=v_document#>>'{producer,region}'
     order by d.exchange_id,d.id desc
   ) select count(distinct identity_map->>'producer_id'),min(identity_map->>'producer_id')
     into v_count,v_inherited_producer from latest;
   if v_count>1 then return (v_base-'producer_id'-'cuvees') || pg_catalog.jsonb_build_object('identity_conflict',true); end if;
   if v_count<>1 then v_inherited_producer:=null; end if;
 end if;
 v_producer:=coalesce(v_direct->>'producer_id',v_inherited_producer);
 if v_producer is not null and v_base ? 'producer_id' and v_base->>'producer_id'<>v_producer then
   return (v_base-'producer_id'-'cuvees') || pg_catalog.jsonb_build_object('identity_conflict',true);
 end if;
 v_producer:=coalesce(v_producer,v_base->>'producer_id');
 if v_direct is null and v_inherited_producer is not null then
   with latest as (
     select distinct on (d.exchange_id) d.exchange_id,d.identity_map,e.document
     from private.common_library_profile_identity_decisions d join private.drinking_window_profile_exchanges e on e.id=d.exchange_id
     where d.exchange_id<>p_id and e.profile_kind='producer'
       and e.document#>>'{producer,id}'=v_document#>>'{producer,id}'
       and e.document#>>'{producer,name}'=v_document#>>'{producer,name}'
       and e.document#>>'{producer,country}'=v_document#>>'{producer,country}'
       and e.document#>>'{producer,region}'=v_document#>>'{producer,region}'
     order by d.exchange_id,d.id desc
   ), matches as (
     select current.value->>'id' key,latest.identity_map#>>array['cuvees',old.value->>'id'] target
     from latest cross join lateral pg_catalog.jsonb_array_elements(latest.document->'cuvees') old
     join lateral pg_catalog.jsonb_array_elements(v_document->'cuvees') current on current.value->>'id'=old.value->>'id'
       and current.value->>'name'=old.value->>'name' and current.value->>'appellation'=old.value->>'appellation'
       and current.value->>'region'=old.value->>'region' and current.value->>'color'=old.value->>'color'
       and current.value->'name_history' is not distinct from old.value->'name_history'
     where latest.identity_map->>'producer_id'=v_inherited_producer
   ), grouped as (
     select key,min(target) target,count(distinct target) targets,bool_and(target is not null) all_mapped
     from matches group by key
   ) select coalesce(pg_catalog.jsonb_object_agg(key,target) filter(where targets=1 and all_mapped),'{}'::jsonb),
       coalesce(pg_catalog.array_agg(key) filter(where targets>1),'{}'::text[])
     into v_inherited_cuvees,v_prior_conflicts from grouped;
 end if;
 v_cuvees:=coalesce(v_base->'cuvees','{}'::jsonb);
 foreach v_key in array v_prior_conflicts loop
   v_cuvees:=v_cuvees-v_key; v_conflicts:=pg_catalog.array_append(v_conflicts,v_key);
 end loop;
 for v_key,v_value in select * from pg_catalog.jsonb_each_text(coalesce(v_direct->'cuvees',v_inherited_cuvees,'{}'::jsonb)) loop
   if v_cuvees ? v_key and v_cuvees->>v_key<>v_value then
     v_cuvees:=v_cuvees-v_key; v_conflicts:=pg_catalog.array_append(v_conflicts,v_key);
   else v_cuvees:=v_cuvees || pg_catalog.jsonb_build_object(v_key,v_value); end if;
 end loop;
 return (v_base-'producer_id'-'cuvees') || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
   'producer_id',v_producer,'cuvees',nullif(v_cuvees,'{}'::jsonb),
   'conflicting_cuvees',case when pg_catalog.cardinality(v_conflicts)>0 then pg_catalog.to_jsonb(v_conflicts) else null end));
end;
$$;

create function public.preview_common_library_profile_identities(p_exchange uuid,p_producer uuid,p_cuvees jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_document jsonb; v_existing jsonb; v_key text; v_value text; v_status text:='ready'; v_result jsonb;
 v_items jsonb:='[]'::jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 select document into v_document from private.drinking_window_profile_exchanges where id=p_exchange and profile_kind='producer';
 if not found then raise exception using errcode='22023', message='Choose an imported producer profile'; end if;
 if p_producer is null or not exists(select 1 from public.wine_reference_producers where id=p_producer)
   or p_cuvees is null or pg_catalog.jsonb_typeof(p_cuvees) is distinct from 'object'
   or (select count(*) from pg_catalog.jsonb_object_keys(p_cuvees))>300 then
   raise exception using errcode='22023', message='Choose a shared producer and existing cuvées';
 end if;
 v_existing:=public.get_reviewed_profile_identity_mappings(p_exchange);
 if (v_existing->>'identity_conflict')::boolean is true
   or (v_existing ? 'producer_id' and v_existing->>'producer_id'<>p_producer::text) then v_status:='conflict'; end if;
 if (select count(*)<>count(distinct value) from pg_catalog.jsonb_each_text(p_cuvees)) then v_status:='conflict'; end if;
 for v_key,v_value in select * from pg_catalog.jsonb_each_text(p_cuvees) loop
   if (select count(*) from pg_catalog.jsonb_array_elements(v_document->'cuvees') c where c.value->>'id'=v_key)<>1
     or v_value is null or v_value !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
     v_status:='conflict';
   elsif not exists(select 1 from public.wine_reference_products where id=v_value::uuid and producer_id=p_producer) then
     v_status:='conflict';
   elsif v_existing#>>array['cuvees',v_key] is not null and v_existing#>>array['cuvees',v_key]<>v_value then
     v_status:='conflict';
   elsif coalesce(v_existing->'conflicting_cuvees','[]'::jsonb) ? v_key then v_status:='conflict';
   end if;
 end loop;
 if v_status='ready' then
   select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('profile_name',c.value->>'name',
     'shared_name',product.canonical_name) order by c.value->>'name'),'[]'::jsonb) into v_items
   from pg_catalog.jsonb_each_text(p_cuvees) mapping
   join lateral pg_catalog.jsonb_array_elements(v_document->'cuvees') c on c.value->>'id'=mapping.key
   join public.wine_reference_products product on product.id=mapping.value::uuid;
 end if;
 v_result:=pg_catalog.jsonb_build_object('exchange_id',p_exchange,'producer_id',p_producer,'cuvees',p_cuvees,
   'existing',v_existing,'status',v_status,'document_sha256',(select document_sha256 from private.drinking_window_profile_exchanges where id=p_exchange),
   'producer_name',(select canonical_name from public.wine_reference_producers where id=p_producer),'cuvee_items',v_items,
   'published',false,'cellars_changed',false);
 return v_result || pg_catalog.jsonb_build_object('preview_sha256',pg_catalog.encode(extensions.digest(
   pg_catalog.convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
end;
$$;

create function public.confirm_common_library_profile_identities(p_exchange uuid,p_producer uuid,p_cuvees jsonb,
 p_preview_sha256 text,p_reason text,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_preview jsonb; v_prior jsonb; v_map jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if p_confirmed is distinct from true or length(pg_catalog.btrim(coalesce(p_reason,''))) not between 20 and 1000 then
   raise exception using errcode='22023', message='Confirm the identities and explain the decision';
 end if;
 lock table private.drinking_window_profile_identity_batches,private.common_library_profile_identity_decisions,
   public.wine_reference_producers,public.wine_reference_products in share row exclusive mode;
 v_preview:=public.preview_common_library_profile_identities(p_exchange,p_producer,p_cuvees);
 if p_preview_sha256 is null or p_preview_sha256 is distinct from v_preview->>'preview_sha256' then
   raise exception using errcode='40001', message='The identities changed; review the preview again';
 end if;
 if v_preview->>'status'<>'ready' then raise exception using errcode='23514', message='Resolve conflicting identities first'; end if;
 v_map:=pg_catalog.jsonb_build_object('producer_id',p_producer,'cuvees',coalesce(v_preview#>'{existing,cuvees}','{}'::jsonb)||p_cuvees);
 select identity_map into v_prior from private.common_library_profile_identity_decisions where exchange_id=p_exchange order by id desc limit 1;
 if v_prior is not distinct from v_map then return pg_catalog.jsonb_build_object('reused',true,'published',false); end if;
 insert into private.common_library_profile_identity_decisions(exchange_id,identity_map,reason,reviewed_by)
   values(p_exchange,v_map,pg_catalog.btrim(p_reason),auth.uid());
 return pg_catalog.jsonb_build_object('reused',false,'published',false);
end;
$$;

-- Fact preparation also serialises against these new decisions, so an
-- identity cannot change between a checked preview and its insertion.
do $migration$
declare v_definition text; v_old text; v_new text;
begin
 v_old:='private.drinking_window_profile_identity_batches,private.common_library_producer_style_imports';
 v_new:='private.drinking_window_profile_identity_batches,private.common_library_profile_identity_decisions,private.common_library_producer_style_imports';
 select pg_catalog.pg_get_functiondef('public.stage_common_library_producer_style(uuid,text,text)'::regprocedure) into v_definition;
 if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
   raise exception 'Producer fact locking changed; refusing unsafe identity lock update';
 end if;
 execute replace(v_definition,v_old,v_new);
 v_old:='private.drinking_window_profile_identity_batches,'||chr(10)||'   private.common_library_cuvee_fact_imports';
 v_new:='private.drinking_window_profile_identity_batches,private.common_library_profile_identity_decisions,'||chr(10)||'   private.common_library_cuvee_fact_imports';
 select pg_catalog.pg_get_functiondef('public.stage_common_library_cuvee_fact(uuid,text,text,text)'::regprocedure) into v_definition;
 if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
   raise exception 'Cuvée fact locking changed; refusing unsafe identity lock update';
 end if;
 execute replace(v_definition,v_old,v_new);
end;
$migration$;
revoke all on function public.get_reviewed_profile_identity_mappings(uuid),
 public.preview_common_library_profile_identities(uuid,uuid,jsonb),
 public.confirm_common_library_profile_identities(uuid,uuid,jsonb,text,text,boolean)
 from public,anon,authenticated,powersync_role;
grant execute on function public.get_reviewed_profile_identity_mappings(uuid),
 public.preview_common_library_profile_identities(uuid,uuid,jsonb),
 public.confirm_common_library_profile_identities(uuid,uuid,jsonb,text,text,boolean) to authenticated;
commit;
