begin;

-- Reuse only decisions already confirmed in a previous exchange of the same
-- explicitly identified producer. Match unchanged cuvée identity descriptors,
-- and refuse to carry a choice when earlier reviewed exchanges disagree.
-- Release-specific appellations never carry over to another vintage.
alter function public.get_reviewed_profile_identity_mappings(uuid) set schema private;
alter function private.get_reviewed_profile_identity_mappings(uuid) rename to get_exchange_reviewed_identity_mappings;
revoke all on function private.get_exchange_reviewed_identity_mappings(uuid) from public,anon,authenticated,powersync_role;

create function public.get_reviewed_profile_identity_mappings(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_document jsonb; v_existing jsonb; v_inherited jsonb; v_producer text;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  select document into v_document from private.drinking_window_profile_exchanges where id=p_id and profile_kind='producer';
  if not found then raise exception using errcode='22023', message='Choose an imported producer profile'; end if;
  v_existing := private.get_exchange_reviewed_identity_mappings(p_id);
  -- A name alone is not sufficient to identify another import. The stable
  -- producer identifier and both location fields must also be present.
  if coalesce(v_document#>>'{producer,id}','')='' or coalesce(v_document#>>'{producer,name}','')=''
    or coalesce(v_document#>>'{producer,country}','')='' or coalesce(v_document#>>'{producer,region}','')='' then
    return v_existing;
  end if;
  if not (v_existing ? 'producer_id') and exists (
    select 1 from private.drinking_window_profile_identity_batches where exchange_id=p_id
  ) then
    return v_existing;
  end if;
  with previous as materialized (
    select e.id,e.document,private.get_exchange_reviewed_identity_mappings(e.id) mapping
    from private.drinking_window_profile_exchanges e
    where e.id<>p_id and e.profile_kind='producer'
      and exists (select 1 from private.drinking_window_profile_identity_batches b where b.exchange_id=e.id)
      and e.document#>>'{producer,id}'=v_document#>>'{producer,id}'
      and e.document#>>'{producer,name}'=v_document#>>'{producer,name}'
      and e.document#>>'{producer,country}'=v_document#>>'{producer,country}'
      and e.document#>>'{producer,region}'=v_document#>>'{producer,region}'
  ), unique_producer as (
    select min(mapping->>'producer_id') id from previous
    having bool_and(mapping->>'producer_id' is not null) and count(distinct mapping->>'producer_id')=1
  )
  select id into v_producer from unique_producer;
  if v_producer is null or (v_existing ? 'producer_id' and v_existing->>'producer_id'<>v_producer) then
    return v_existing;
  end if;
  with previous as materialized (
    select e.document,private.get_exchange_reviewed_identity_mappings(e.id) mapping
    from private.drinking_window_profile_exchanges e
    where e.id<>p_id and e.profile_kind='producer'
      and exists (select 1 from private.drinking_window_profile_identity_batches b where b.exchange_id=e.id)
      and e.document#>>'{producer,id}'=v_document#>>'{producer,id}'
      and e.document#>>'{producer,name}'=v_document#>>'{producer,name}'
      and e.document#>>'{producer,country}'=v_document#>>'{producer,country}'
      and e.document#>>'{producer,region}'=v_document#>>'{producer,region}'
  ), current_cuvees as (
    select c.value cuvee from pg_catalog.jsonb_array_elements(v_document->'cuvees') c
  ), touched as (
    select distinct pg_catalog.split_part(release_key,'|',1) cuvee_id
    from private.drinking_window_profile_identity_batches b
    cross join lateral pg_catalog.unnest(b.selected_release_keys) release_key where b.exchange_id=p_id
  ), matches as (
    select current.cuvee->>'id' key,previous.mapping#>>array['cuvees',old.value->>'id'] target
    from previous cross join lateral pg_catalog.jsonb_array_elements(previous.document->'cuvees') old
    join current_cuvees current on current.cuvee->>'id'=old.value->>'id'
      and current.cuvee->>'name'=old.value->>'name'
      and current.cuvee->>'appellation'=old.value->>'appellation'
      and current.cuvee->>'region'=old.value->>'region'
      and current.cuvee->>'color'=old.value->>'color'
      and current.cuvee->'name_history' is not distinct from old.value->'name_history'
    where previous.mapping->>'producer_id'=v_producer
  ), unique_cuvees as (
    select key,min(target) target from matches
      where not exists(select 1 from touched where cuvee_id=matches.key)
      group by key having bool_and(target is not null) and count(distinct target)=1
  ), current_places as (
    select distinct 'regions'::text kind,cuvee->>'region' key from current_cuvees
    union select distinct 'appellations'::text,cuvee->>'appellation' from current_cuvees
  ), places as (
    select place.kind,place.key,previous.mapping#>>array[place.kind,place.key] target
    from previous cross join current_places place
    where place.key is not null and previous.mapping->>'producer_id'=v_producer
      and exists (select 1 from pg_catalog.jsonb_array_elements(previous.document->'cuvees') old
        where old.value->>case place.kind when 'regions' then 'region' else 'appellation' end=place.key)
      and not exists (select 1 from current_cuvees current join touched on touched.cuvee_id=current.cuvee->>'id'
        where current.cuvee->>case place.kind when 'regions' then 'region' else 'appellation' end=place.key)
  ), unique_places as (
    select kind,key,min(target) target from places group by kind,key having bool_and(target is not null) and count(distinct target)=1
  )
  select pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'producer_id',v_producer,
    'cuvees',(select pg_catalog.jsonb_object_agg(key,target) from unique_cuvees),
    'regions',(select pg_catalog.jsonb_object_agg(key,target) from unique_places where kind='regions'),
    'appellations',(select pg_catalog.jsonb_object_agg(key,target) from unique_places where kind='appellations')
  )) into v_inherited;
  -- Explicit choices on the current exchange override inherited defaults.
  return (v_inherited || v_existing) || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'cuvees',coalesce(v_inherited->'cuvees','{}'::jsonb)||coalesce(v_existing->'cuvees','{}'::jsonb),
    'regions',coalesce(v_inherited->'regions','{}'::jsonb)||coalesce(v_existing->'regions','{}'::jsonb),
    'appellations',coalesce(v_inherited->'appellations','{}'::jsonb)||coalesce(v_existing->'appellations','{}'::jsonb)));
end;
$$;
revoke all on function public.get_reviewed_profile_identity_mappings(uuid) from public,anon,authenticated,powersync_role;
grant execute on function public.get_reviewed_profile_identity_mappings(uuid) to authenticated;

commit;
