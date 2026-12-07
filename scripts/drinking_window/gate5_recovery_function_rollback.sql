-- Emergency compatibility rollback for migration 20261129120000 ONLY.
-- Execute on production only after explicit operator authorization and a
-- current backup. This does not change or publish any reference, wine,
-- household or runtime switch. It hides the new previous-version recovery
-- capability while keeping the frontend compatible with the older response.
-- The migration ledger is deliberately not rewritten: follow up with a
-- reviewed compensating migration before the next normal deployment.
-- Exact function fingerprints make this fail closed if either has changed.
begin;
do $rollback$
declare
  v_copy text;
  v_workspace text;
  v_copy_old text := $$status in ('draft', 'active', 'superseded')$$;
  v_workspace_old text := $$v.status in ('draft', 'active', 'superseded')$$;
begin
  select pg_catalog.pg_get_functiondef('public.create_drinking_window_working_draft(uuid)'::regprocedure)
    into v_copy;
  select pg_catalog.pg_get_functiondef('public.get_drinking_window_release_workspace()'::regprocedure)
    into v_workspace;
  if pg_catalog.md5(v_copy) <> '97485dab2ea21cae13f01bd10a0f5890'
     or pg_catalog.md5(v_workspace) <> 'c1f9892feba8152aa686a64342f4c48f'
     or position(v_copy_old in v_copy) = 0
     or position(v_workspace_old in v_workspace) = 0 then
    raise exception using errcode='40001',
      message='Recovery functions have changed; stop and prepare a reviewed rollback';
  end if;
  execute pg_catalog.replace(v_copy, v_copy_old, $$status in ('draft', 'active')$$);
  execute pg_catalog.replace(v_workspace, v_workspace_old, $$v.status in ('draft', 'active')$$);
end;
$rollback$;
commit;
