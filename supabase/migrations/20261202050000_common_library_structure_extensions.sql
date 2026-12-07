begin;

-- Additional, queryable sensory dimensions live beside the existing typed
-- structure row. Keeping them separate preserves hashes of older snapshots.
create table public.common_library_structure_details (
 revision_id uuid primary key references public.common_library_structure_facts(revision_id),
 concentration numeric(3,2) check (concentration between 0 and 5),
 model_confidence text check (model_confidence in ('low','medium','high')),
 interpretation text not null check (interpretation='modelled_hypothesis'),
 language text not null check (language ~ '^[a-z]{2}(-[A-Z]{2})?$'),
 source_scope text check (length(pg_catalog.btrim(source_scope)) between 1 and 300),
 source_interpretation text check (length(pg_catalog.btrim(source_interpretation)) between 1 and 300)
);
create table public.common_library_structure_aromas (
 revision_id uuid not null references public.common_library_structure_details(revision_id),
 position integer not null check (position between 1 and 100),
 aroma_name text not null check (length(pg_catalog.btrim(aroma_name)) between 1 and 150),
 primary key (revision_id,position)
);
create index common_library_structure_aromas_name_idx on public.common_library_structure_aromas
 (private.normalize_wine_reference_text(aroma_name));
alter table public.common_library_structure_details enable row level security;
alter table public.common_library_structure_aromas enable row level security;
revoke all on public.common_library_structure_details,public.common_library_structure_aromas
 from public,anon,authenticated,powersync_role,service_role;

create function private.guard_common_library_structure_extension()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_family text; v_status text;
begin
 v_id:=case when tg_op='DELETE' then old.revision_id else new.revision_id end;
 if tg_op='UPDATE' and new.revision_id is distinct from old.revision_id then
  raise exception using errcode='23514', message='A fact detail cannot change revision';
 end if;
 select fact_family,review_status into v_family,v_status from public.common_library_fact_revisions where id=v_id for share;
 if not found or v_status<>'draft' or v_family<>'structure' then
  raise exception using errcode='23514', message='Only a draft structure fact can be edited';
 end if;
 return case when tg_op='DELETE' then old else new end;
end;
$$;
revoke all on function private.guard_common_library_structure_extension() from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_structure_details_guard before insert or update or delete
 on public.common_library_structure_details for each row execute function private.guard_common_library_structure_extension();
create trigger common_library_structure_aromas_guard before insert or update or delete
 on public.common_library_structure_aromas for each row execute function private.guard_common_library_structure_extension();

create function private.common_library_structure_extras(p_revision_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
 select coalesce((select pg_catalog.jsonb_build_object('concentration',d.concentration,
  'model_confidence',d.model_confidence,'interpretation',d.interpretation,'language',d.language,
  'source_scope',d.source_scope,'source_interpretation',d.source_interpretation,
  'aromas',coalesce((select pg_catalog.jsonb_agg(a.aroma_name order by a.position)
    from public.common_library_structure_aromas a where a.revision_id=d.revision_id),'[]'::jsonb))
  from public.common_library_structure_details d where d.revision_id=p_revision_id),'{}'::jsonb)
$$;
revoke all on function private.common_library_structure_extras(uuid) from public,anon,authenticated,powersync_role,service_role;

-- The empty object leaves existing serialized structure rows, and therefore
-- previously recorded snapshot hashes, byte-for-byte unchanged.
do $$
declare v_def text; v_old text; v_new text; v_signature regprocedure;
begin
 v_signature:='private.common_library_fact_review_fingerprint(uuid)'::regprocedure;
 v_def:=pg_catalog.pg_get_functiondef(v_signature);
 v_old:=$old$'structure',pg_catalog.to_jsonb(s),$old$;
 v_new:=$new$'structure',pg_catalog.to_jsonb(s) || private.common_library_structure_extras(r.id),$new$;
 if pg_catalog.strpos(v_def,v_old)=0 then raise exception 'Unexpected fact fingerprint definition'; end if;
 execute pg_catalog.replace(v_def,v_old,v_new);

 v_signature:='private.common_library_fact_preview_detail(uuid)'::regprocedure;
 v_def:=pg_catalog.pg_get_functiondef(v_signature);
 v_old:=$old$'structure',pg_catalog.to_jsonb(s)-'revision_id',$old$;
 v_new:=$new$'structure',(pg_catalog.to_jsonb(s)-'revision_id') || private.common_library_structure_extras(r.id),$new$;
 if pg_catalog.strpos(v_def,v_old)=0 then raise exception 'Unexpected fact comparison definition'; end if;
 execute pg_catalog.replace(v_def,v_old,v_new);

 v_signature:='public.get_common_library_subject_facts(text,uuid,integer,integer)'::regprocedure;
 v_def:=pg_catalog.pg_get_functiondef(v_signature);
 v_old:=$old$'alcohol',structure.alcohol,'freshness',structure.freshness,'savory',structure.savory) else null end,$old$;
 v_new:=$new$'alcohol',structure.alcohol,'freshness',structure.freshness,'savory',structure.savory) || private.common_library_structure_extras(r.id) else null end,$new$;
 if pg_catalog.strpos(v_def,v_old)=0 then raise exception 'Unexpected curator fact reader definition'; end if;
 execute pg_catalog.replace(v_def,v_old,v_new);

 v_signature:='public.get_published_common_library_facts(text,uuid,integer,integer)'::regprocedure;
 v_def:=pg_catalog.pg_get_functiondef(v_signature);
 v_old:=$old$'tannin',s.tannin,'sweetness',s.sweetness,'alcohol',s.alcohol,'freshness',s.freshness,'savory',s.savory) else null end,$old$;
 v_new:=$new$'tannin',s.tannin,'sweetness',s.sweetness,'alcohol',s.alcohol,'freshness',s.freshness,'savory',s.savory) || private.common_library_structure_extras(m.id) else null end,$new$;
 if pg_catalog.strpos(v_def,v_old)=0 then raise exception 'Unexpected published fact reader definition'; end if;
 execute pg_catalog.replace(v_def,v_old,v_new);
end;
$$;

-- Every decision and atomic publication taking the original detail-table lock
-- must lock the extensions in the same order before calculating fingerprints.
do $$
declare v_signature regprocedure; v_def text; v_old text:='public.common_library_structure_facts,';
 v_new text:='public.common_library_structure_facts,public.common_library_structure_details,public.common_library_structure_aromas,';
begin
 foreach v_signature in array array[
 'public.review_common_library_fact(uuid,text,text)'::regprocedure,
 'public.prepare_common_library_fact_revision(uuid,uuid,text,text)'::regprocedure,
 'public.assess_common_library_fact_source(uuid,uuid,text,uuid,text,text,text,text,text,text,boolean,boolean)'::regprocedure,
 'private.materialize_common_library_fact_revision(uuid,text)'::regprocedure,
 'private.materialize_common_library_fact_restore(uuid,text)'::regprocedure,
 'private.publish_common_library_fact_release(uuid,text,uuid,text)'::regprocedure,
 'private.publish_common_library_window_revision(uuid,text)'::regprocedure
 ] loop
  v_def:=pg_catalog.pg_get_functiondef(v_signature);
  if pg_catalog.strpos(v_def,v_old)=0 then raise exception 'Unexpected lock list in %',v_signature; end if;
  execute pg_catalog.replace(v_def,v_old,v_new);
 end loop;
end;
$$;
commit;
