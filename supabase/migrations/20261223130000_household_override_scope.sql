-- A saved household override must not silently follow a changed bottle.
-- Historical records lack an identity snapshot and remain recoverable.
begin;
create table private.wine_override_identity (
 household_id uuid not null, wine_id uuid not null,
 kind text not null check (kind in ('maturity','serving')),
 identity_fingerprint text not null,
 primary key (household_id,wine_id,kind),
 foreign key (wine_id,household_id) references public.wines(id,household_id) on delete cascade
);
revoke all on private.wine_override_identity from public,anon,authenticated,powersync_role,service_role;

create function private.clear_wine_override_identity() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_op='DELETE' or (old.household_id,old.wine_id) is distinct from (new.household_id,new.wine_id) then
    delete from private.wine_override_identity where household_id=old.household_id and wine_id=old.wine_id and kind=tg_argv[0];
  end if;
  return case when tg_op='DELETE' then old else new end;
end $$;
revoke all on function private.clear_wine_override_identity() from public,anon,authenticated,powersync_role,service_role;
create trigger maturity_override_identity after update of household_id,wine_id or delete on public.wine_maturity_overrides
 for each row execute function private.clear_wine_override_identity('maturity');
create trigger serving_override_identity after update of household_id,wine_id or delete on public.wine_serving_overrides
 for each row execute function private.clear_wine_override_identity('serving');

create function private.household_override_scope(w public.wines) returns text
language sql stable security definer set search_path='' as $$
 select encode(extensions.digest(convert_to(jsonb_build_array(private.recommendation_wine_identity(w),
  w.producer,w.cuvee,w.vintage,w.format_ml,w.color,w.sweetness_category,w.appellation,w.area,w.classification,
  w.wine_reference_type,w.wine_reference_id,w.country,w.vineyard,w.grape_composition,w.alcohol_percent)::text,'UTF8'),'sha256'),'hex')
$$;
revoke all on function private.household_override_scope(public.wines) from public,anon,authenticated,powersync_role,service_role;

create function public.wine_override_applicable(p_wine uuid,p_kind text) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((select private.is_household_member(w.household_id) and i.identity_fingerprint=private.household_override_scope(w)
   from public.wines w join private.wine_override_identity i on i.household_id=w.household_id and i.wine_id=w.id and i.kind=p_kind
   where w.id=p_wine and w.merged_into_wine_id is null),false)
$$;
revoke all on function public.wine_override_applicable(uuid,text) from public,anon,powersync_role,service_role;
grant execute on function public.wine_override_applicable(uuid,text) to authenticated;
create policy maturity_override_identity on public.wine_maturity_overrides
 as restrictive for select to authenticated using (public.wine_override_applicable(wine_id,'maturity'));
create policy serving_override_identity on public.wine_serving_overrides
 as restrictive for select to authenticated using (public.wine_override_applicable(wine_id,'serving'));

do $patch$
declare signature text; original text; body text;
begin
 foreach signature in array array['private.household_maturity_legacy_batch(uuid,uuid[])','public.get_wine_maturity_before_references(uuid)'] loop
  original:=pg_get_functiondef(signature::regprocedure);
  body:=replace(original, $old$and override.wine_id = wine.id$old$,
   $new$and override.wine_id = wine.id and public.wine_override_applicable(wine.id,'maturity')$new$);
  if body=original then raise exception 'Unexpected override join: %',signature; end if;
  execute body;
 end loop;
 original:=pg_get_functiondef('public.get_wine_personal_guidance_before_editorial_sharing(uuid)'::regprocedure);
 body:=replace(original, $old$and serving.wine_id = p_wine_id;$old$,
  $new$and serving.wine_id = p_wine_id and public.wine_override_applicable(p_wine_id,'serving');$new$);
 if body=original then raise exception 'Unexpected serving override lookup'; end if;
 execute body;
end;
$patch$;

create function private.wine_override_saved(p_wine uuid,p_kind text) returns jsonb
language sql stable security definer set search_path='' as $$
 select case p_kind when 'maturity' then (select to_jsonb(o) from public.wine_maturity_overrides o where o.wine_id=p_wine)
 when 'serving' then (select to_jsonb(o) from public.wine_serving_overrides o where o.wine_id=p_wine) end
$$;
revoke all on function private.wine_override_saved(uuid,text) from public,anon,authenticated,powersync_role,service_role;
create function private.wine_identity_snapshot(w public.wines) returns jsonb
language sql immutable set search_path='' as $$
 select jsonb_build_array(w.producer,w.cuvee,w.vintage,w.format_ml,w.color,w.sweetness_category,w.appellation,w.area,
  w.classification,w.wine_reference_type,w.wine_reference_id,w.country,w.vineyard,w.grape_composition,w.alcohol_percent,w.merged_into_wine_id)
$$;
revoke all on function private.wine_identity_snapshot(public.wines) from public,anon,authenticated,powersync_role,service_role;
create function private.wine_edit_token(p_wine uuid) returns text
language sql stable security definer set search_path='' as $$
 select encode(extensions.digest(convert_to(jsonb_build_array(w.household_id,w.id,private.household_override_scope(w),w.xmin::text)::text,'UTF8'),'sha256'),'hex')
 from public.wines w where w.id=p_wine
$$;
revoke all on function private.wine_edit_token(uuid) from public,anon,authenticated,powersync_role,service_role;
create function private.wine_override_confirmation_token(w public.wines,p_kind text) returns text
language sql stable security definer set search_path='' as $$
 select encode(extensions.digest(convert_to(jsonb_build_array(private.wine_edit_token(w.id),p_kind,
  private.wine_override_saved(w.id,p_kind),
  (select i.identity_fingerprint from private.wine_override_identity i where i.household_id=w.household_id and i.wine_id=w.id and i.kind=p_kind))::text,'UTF8'),'sha256'),'hex')
$$;
revoke all on function private.wine_override_confirmation_token(public.wines,text) from public,anon,authenticated,powersync_role,service_role;
create function private.bind_wine_override(w public.wines,p_kind text) returns void
language sql security definer set search_path='' as $$
 insert into private.wine_override_identity values(w.household_id,w.id,p_kind,private.household_override_scope(w))
 on conflict (household_id,wine_id,kind) do update set identity_fingerprint=excluded.identity_fingerprint
$$;
revoke all on function private.bind_wine_override(public.wines,text) from public,anon,authenticated,powersync_role,service_role;

-- Legacy writes cannot prove which identity was displayed. Reject them without
-- changing saved guidance; checked writes validate the displayed identity.
create or replace function public.set_wine_maturity_override(p_wine_id uuid,p_first_trial_year integer,p_best_start_year integer,
 p_best_end_year integer,p_drink_by_year integer,p_storage_purpose text default null,p_note text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform private.require_wine_owner(p_wine_id);
 raise exception using errcode='40001',message='Update the application and review the current bottle before editing saved guidance';
end $$;
create or replace function public.set_wine_serving_override(p_wine_id uuid,p_temperature_min_c numeric,p_temperature_max_c numeric,
 p_aeration_min_minutes integer,p_aeration_max_minutes integer,p_method text,p_note text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform private.require_wine_owner(p_wine_id);
 raise exception using errcode='40001',message='Update the application and review the current bottle before editing saved guidance';
end $$;
create or replace function public.clear_wine_maturity_override(p_wine_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
 perform private.require_wine_owner(p_wine_id);
 raise exception using errcode='40001',message='Update the application and review the current bottle before editing saved guidance';
end $$;
create or replace function public.clear_wine_serving_override(p_wine_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
 perform private.require_wine_owner(p_wine_id);
 raise exception using errcode='40001',message='Update the application and review the current bottle before editing saved guidance';
end $$;

create function public.set_wine_maturity_override_checked(p_wine_id uuid,p_identity_token text,p_first_trial_year integer,p_best_start_year integer,
 p_best_end_year integer,p_drink_by_year integer,p_storage_purpose text default null,p_note text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare h uuid; w public.wines%rowtype;
begin
 h:=private.require_wine_owner(p_wine_id);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(h::text,0));
 select * into strict w from public.wines where id=p_wine_id and household_id=h for update;
 perform private.require_wine_owner(p_wine_id);
 if private.wine_override_saved(p_wine_id,'maturity') is not null and not public.wine_override_applicable(p_wine_id,'maturity') then
   raise exception using errcode='40001',message='Review the preserved override before changing it'; end if;
 if w.merged_into_wine_id is not null or p_identity_token is distinct from private.wine_override_confirmation_token(w,'maturity') then
   raise exception using errcode='40001',message='Wine identity changed; review the override again'; end if;
 perform private.set_wine_maturity_override_unchecked(p_wine_id,p_first_trial_year,p_best_start_year,p_best_end_year,p_drink_by_year,p_storage_purpose,p_note);
 perform private.bind_wine_override(w,'maturity');
 return public.get_wine_maturity(p_wine_id);
end $$;
create function public.set_wine_serving_override_checked(p_wine_id uuid,p_identity_token text,p_temperature_min_c numeric,p_temperature_max_c numeric,
 p_aeration_min_minutes integer,p_aeration_max_minutes integer,p_method text,p_note text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare h uuid; w public.wines%rowtype;
begin
 h:=private.require_wine_owner(p_wine_id);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(h::text,0));
 select * into strict w from public.wines where id=p_wine_id and household_id=h for update;
 perform private.require_wine_owner(p_wine_id);
 if private.wine_override_saved(p_wine_id,'serving') is not null and not public.wine_override_applicable(p_wine_id,'serving') then
   raise exception using errcode='40001',message='Review the preserved override before changing it'; end if;
 if w.merged_into_wine_id is not null or p_identity_token is distinct from private.wine_override_confirmation_token(w,'serving') then
   raise exception using errcode='40001',message='Wine identity changed; review the override again'; end if;
 perform private.set_wine_serving_override_unchecked(p_wine_id,p_temperature_min_c,p_temperature_max_c,p_aeration_min_minutes,p_aeration_max_minutes,p_method,p_note);
 perform private.bind_wine_override(w,'serving');
 return public.get_wine_personal_guidance(p_wine_id);
end $$;

create function public.clear_wine_maturity_override_checked(p_wine_id uuid,p_identity_token text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare h uuid; w public.wines%rowtype;
begin
 h:=private.require_wine_owner(p_wine_id);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(h::text,0));
 select * into strict w from public.wines where id=p_wine_id and household_id=h for update;
 perform private.require_wine_owner(p_wine_id);
 if private.wine_override_saved(p_wine_id,'maturity') is not null and not public.wine_override_applicable(p_wine_id,'maturity') then
   raise exception using errcode='40001',message='Review the preserved override before changing it'; end if;
 if w.merged_into_wine_id is not null or p_identity_token is distinct from private.wine_override_confirmation_token(w,'maturity') then
  raise exception using errcode='40001',message='Wine or saved override changed; review it again'; end if;
 return private.clear_wine_maturity_override_unchecked(p_wine_id);
end $$;
create function public.clear_wine_serving_override_checked(p_wine_id uuid,p_identity_token text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare h uuid; w public.wines%rowtype;
begin
 h:=private.require_wine_owner(p_wine_id);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(h::text,0));
 select * into strict w from public.wines where id=p_wine_id and household_id=h for update;
 perform private.require_wine_owner(p_wine_id);
 if private.wine_override_saved(p_wine_id,'serving') is not null and not public.wine_override_applicable(p_wine_id,'serving') then
   raise exception using errcode='40001',message='Review the preserved override before changing it'; end if;
 if w.merged_into_wine_id is not null or p_identity_token is distinct from private.wine_override_confirmation_token(w,'serving') then
  raise exception using errcode='40001',message='Wine or saved override changed; review it again'; end if;
 return private.clear_wine_serving_override_unchecked(p_wine_id);
end $$;
create function public.get_wine_override_recovery(p_wine uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare h uuid; w public.wines%rowtype;
begin
 h:=private.require_wine_owner(p_wine);
 select * into strict w from public.wines where id=p_wine and household_id=h;
 return jsonb_build_object('wine_identity_token',private.wine_edit_token(w.id),
   'wine_identity', jsonb_build_array(w.producer,w.cuvee,w.vintage,w.format_ml,w.color,w.sweetness_category,w.appellation,w.area,w.classification,w.wine_reference_type,w.wine_reference_id,w.country,w.vineyard,w.grape_composition,w.alcohol_percent,w.merged_into_wine_id),
   'maturity',case when not public.wine_override_applicable(p_wine,'maturity') then
      (select jsonb_build_object('saved',to_jsonb(o)-'household_id'-'wine_id'-'created_by',
       'confirmation_token',private.wine_override_confirmation_token(w,'maturity'))
       from public.wine_maturity_overrides o where o.household_id=h and o.wine_id=p_wine) end,
   'serving',case when not public.wine_override_applicable(p_wine,'serving') then
      (select jsonb_build_object('saved',to_jsonb(o)-'household_id'-'wine_id'-'updated_by',
       'confirmation_token',private.wine_override_confirmation_token(w,'serving'))
       from public.wine_serving_overrides o where o.household_id=h and o.wine_id=p_wine) end);
end $$;
create function public.reconfirm_wine_override(p_wine uuid,p_kind text,p_confirmation_token text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare h uuid; w public.wines%rowtype;
begin
 h:=private.require_wine_owner(p_wine);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(h::text,0));
 select * into strict w from public.wines where id=p_wine and household_id=h for update;
 perform private.require_wine_owner(p_wine);
 if w.merged_into_wine_id is not null then raise exception using errcode='40001',message='Wine identity changed; review the saved override again'; end if;
 if p_kind is null or p_kind not in ('maturity','serving') then
   raise exception using errcode='22023',message='Choose an override type'; end if;
 if p_kind='maturity' then perform 1 from public.wine_maturity_overrides where household_id=h and wine_id=p_wine for update;
 else perform 1 from public.wine_serving_overrides where household_id=h and wine_id=p_wine for update; end if;
 if not found or p_confirmation_token is distinct from private.wine_override_confirmation_token(w,p_kind) then
   raise exception using errcode='40001',message='Wine or saved override changed; review it again'; end if;
 perform private.bind_wine_override(w,p_kind);
 return jsonb_build_object('saved',true);
end $$;
revoke all on function public.set_wine_maturity_override_checked(uuid,text,integer,integer,integer,integer,text,text),
 public.set_wine_serving_override_checked(uuid,text,numeric,numeric,integer,integer,text,text),
 public.get_wine_override_recovery(uuid),public.reconfirm_wine_override(uuid,text,text),
 public.clear_wine_maturity_override_checked(uuid,text),public.clear_wine_serving_override_checked(uuid,text) from public,anon,powersync_role,service_role;
grant execute on function public.set_wine_maturity_override_checked(uuid,text,integer,integer,integer,integer,text,text),
 public.set_wine_serving_override_checked(uuid,text,numeric,numeric,integer,integer,text,text),
 public.get_wine_override_recovery(uuid),public.reconfirm_wine_override(uuid,text,text),
 public.clear_wine_maturity_override_checked(uuid,text),public.clear_wine_serving_override_checked(uuid,text) to authenticated;
-- Linking or detaching a reference is an explicit owner decision about the
-- same bottle. Preserve an already bound household override when its own
-- vintage and colour remain explicit; never infer a binding for legacy data.
do $patch$
declare original text:=pg_get_functiondef('public.set_library_link(uuid,uuid,text,text,text,boolean,jsonb)'::regprocedure); body text;
begin
 body:=replace(original, $old$  if private.require_household_member(h)<>'owner' then raise exception using errcode='42501',message='Owner required'; end if;
  select * into strict w$old$,
  $new$  if private.require_household_member(h)<>'owner' then raise exception using errcode='42501',message='Owner required'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(h::text,0));
  if private.require_household_member(h)<>'owner' then raise exception using errcode='42501',message='Owner required'; end if;
  select * into strict w$new$);
 body:=replace(body, $old$selected_wine public.wines%rowtype;$old$,
  $new$selected_wine public.wines%rowtype; keep_maturity boolean:=false; keep_serving boolean:=false;$new$);
 body:=replace(body, $old$  update public.wines set wine_reference_id=new_ref,$old$,
  $new$  if w.vintage is not null and w.color in ('red','white','rose','orange') then
    keep_maturity:=public.wine_override_applicable(w.id,'maturity');
    keep_serving:=public.wine_override_applicable(w.id,'serving');
  end if;
  update public.wines set wine_reference_id=new_ref,$new$);
 body:=replace(body, $old$  return public.get_library_link(w.id);$old$,
  $new$  select * into strict w from public.wines where id=w.id;
  if keep_maturity then perform private.bind_wine_override(w,'maturity'); end if;
  if keep_serving then perform private.bind_wine_override(w,'serving'); end if;
  return public.get_library_link(w.id);$new$);
 if body=original or strpos(body,'keep_maturity:=')=0 or strpos(body,'private.bind_wine_override(w,''maturity'')')=0 then
   raise exception 'Unexpected explicit reference link'; end if;
 execute body;
end;
$patch$;

-- The token is obtained with the same authorised read that produced the
-- displayed identity; checked writes revalidate it while holding the row lock.
do $patch$
declare original text; body text;
begin
 original:=pg_get_functiondef('public.get_wine_maturity(uuid)'::regprocedure);
 body:=replace(original, $old$return details || jsonb_build_object('effective_source',decision->'effective_source',$old$,
  $new$return details || jsonb_build_object('wine_edit_token', private.wine_edit_token(p_wine_id), 'wine_identity_token',
    (select private.wine_override_confirmation_token(w,'maturity') from public.wines w where w.id=p_wine_id),
    'wine_identity', (select jsonb_build_array(w.producer,w.cuvee,w.vintage,w.format_ml,w.color,w.sweetness_category,w.appellation,w.area,w.classification,w.wine_reference_type,w.wine_reference_id,w.country,w.vineyard,w.grape_composition,w.alcohol_percent,w.merged_into_wine_id) from public.wines w where w.id=p_wine_id),
    'effective_source',decision->'effective_source',$new$);
 if body=original then raise exception 'Unexpected maturity token hook'; end if;
 execute body;
 original:=pg_get_functiondef('public.get_wine_personal_guidance(uuid)'::regprocedure);
 body:=replace(original, $old$return v_result || jsonb_build_object('editorial_guidance',jsonb_build_object($old$,
  $new$return v_result || jsonb_build_object('wine_edit_token', private.wine_edit_token(p_wine_id), 'wine_identity_token',
    (select private.wine_override_confirmation_token(w,'serving') from public.wines w where w.id=p_wine_id),
    'wine_identity', (select jsonb_build_array(w.producer,w.cuvee,w.vintage,w.format_ml,w.color,w.sweetness_category,w.appellation,w.area,w.classification,w.wine_reference_type,w.wine_reference_id,w.country,w.vineyard,w.grape_composition,w.alcohol_percent,w.merged_into_wine_id) from public.wines w where w.id=p_wine_id),
    'editorial_guidance',jsonb_build_object($new$);
 if body=original then raise exception 'Unexpected serving token hook'; end if;
 execute body;
end;
$patch$;

commit;
