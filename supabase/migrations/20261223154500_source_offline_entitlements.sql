-- A reviewed source item may separately authorize a short-lived offline label
-- and wine relationship. Online display/reuse alone never grants this right.
begin;
alter table private.dish_reference_import_items add column offline_grant jsonb;

do $patch$
declare original text:=pg_get_functiondef('public.import_reviewed_dish_reference(jsonb)'::regprocedure); changed text;
begin
 changed:=replace(original,
  $old$"rights_basis":{"type":"string","minLength":10,"maxLength":1000}}}},
   "unresolved"$old$,
  $new$"rights_basis":{"type":"string","minLength":10,"maxLength":1000},
     "offline":{"type":["object","null"],"additionalProperties":false,
      "required":["language","text","valid_until","label_basis","relationship_basis","audience"],
      "properties":{"language":{"enum":["en","fr"]},"text":{"type":"string","minLength":2,"maxLength":200},
       "valid_until":{"type":"string","format":"date-time"},"label_basis":{"type":"string","minLength":10,"maxLength":1000},
       "relationship_basis":{"type":"string","minLength":10,"maxLength":1000},
       "audience":{"type":"object","additionalProperties":false,"required":["scope"],"properties":{
        "scope":{"enum":["household","all-authorized-households"]},"household_id":{"type":["string","null"],"format":"uuid"}}}}}}}},
   "unresolved"$new$);
 changed:=replace(changed,
  $old$(item->>'reviewed_by')::uuid,item->>'review_basis',item->>'rights_basis');
 end loop;
 insert into private.dish_reference_import_heads$old$,
  $new$(item->>'reviewed_by')::uuid,item->>'review_basis',item->>'rights_basis',null);
  if item->'offline' is not null and item->'offline'<>'null'::jsonb then
   if item->>'resolution'<>'precise' or length(btrim(item#>>'{offline,label_basis}'))<10
     or length(btrim(item#>>'{offline,relationship_basis}'))<10 then
    raise exception 'Offline label and relationship each require explicit rights'; end if;
   if (item#>>'{offline,audience,scope}'='household' and item#>>'{offline,audience,household_id}' is null)
     or (item#>>'{offline,audience,scope}'='all-authorized-households' and item#>>'{offline,audience,household_id}' is not null) then
    raise exception 'Offline rights require an explicit valid audience'; end if;
   if item#>>'{offline,audience,scope}'='household' then
    perform (item#>>'{offline,audience,household_id}')::uuid;
   end if;
   if item#>>'{offline,text}' is distinct from replace(source_document->'pairing_profiles'->(item->>'profile_index')::integer->'pairings'->(item->>'item_index')::integer->>'dish_key','_',' ')
     or item#>>'{offline,language}' is distinct from split_part(replace(lower(source_document->>'language'),'_','-'),'-',1) then
    raise exception 'Offline label must be the exact source language and label'; end if;
   if (item#>>'{offline,valid_until}')::timestamptz<=statement_timestamp()
     or (item#>>'{offline,valid_until}')::timestamptz>statement_timestamp()+interval '10 years' then
    raise exception 'Offline rights require a bounded future expiry'; end if;
   update private.dish_reference_import_items set offline_grant=item->'offline'
    where reference=ref and version=ver and source_kind=item->>'source_kind' and source_ref=item->>'source_ref'
     and profile_index=(item->>'profile_index')::integer and item_index=(item->>'item_index')::integer;
  end if;
 end loop;
 insert into private.dish_reference_import_heads$new$);
 if changed=original or strpos(changed,'Offline label must be the exact source language and label')=0
   or strpos(changed,'"offline":{"type":["object","null"]')=0 then
  raise exception 'Unexpected reviewed item importer definition'; end if;
 execute changed;
end $patch$;

do $patch$
declare original text:=pg_get_functiondef('public.get_wine_dish_references(uuid)'::regprocedure); changed text;
begin
 changed:=replace(original,
  $old$x.dish_id,x.raw_key,x.language,x.strength,x.rationale,x.sources,x.source_kind,
   x.format_ml$old$,
  $new$x.dish_id,x.raw_key,x.language,x.strength,x.rationale,x.sources,x.source_kind,x.source_ref,x.profile_index,x.item_index,
   x.format_ml$new$);
 changed:=replace(changed,
  $old$'source_names',g.source_names,'wine_identity',private.wine_identity_snapshot(w),'wine_edit_token',private.wine_edit_token(w.id),$old$,
  $new$'source_names',g.source_names,'wine_identity',private.wine_identity_snapshot(w),'wine_edit_token',private.wine_edit_token(w.id),
   'offline_labels',coalesce((select jsonb_agg(jsonb_build_object('text',r.offline_grant->>'text','language',r.offline_grant->>'language',
     'user_id',auth.uid(),'household_id',w.household_id,'wine_id',w.id,'wine_identity',private.wine_identity_snapshot(w),
     'wine_edit_token',private.wine_edit_token(w.id),'server_time',statement_timestamp(),
     'expires_at',least((r.offline_grant->>'valid_until')::timestamptz,private.dish_authorization_deadline(w.household_id),statement_timestamp()+interval '1 hour')) order by r.offline_grant->>'language',r.reference)
    from matches m join private.dish_reference_import_items r on r.source_kind=m.source_kind and r.source_ref=m.source_ref
      and r.profile_index=m.profile_index and r.item_index=m.item_index and r.dish_id=g.dish_id
    join private.dish_reference_import_heads h on h.reference=r.reference and h.version=r.version
    where m.dish_id=g.dish_id and r.offline_grant is not null
      and (r.offline_grant#>>'{audience,scope}'='all-authorized-households'
       or (r.offline_grant#>>'{audience,scope}'='household' and (r.offline_grant#>>'{audience,household_id}')::uuid=w.household_id))
      and (r.offline_grant->>'valid_until')::timestamptz>statement_timestamp()
    ),'[]'::jsonb),$new$);
 if changed=original or strpos(changed,'''offline_labels''')=0 or strpos(changed,'m.source_ref')=0 then
  raise exception 'Unexpected wine dish source reader definition'; end if;
 execute changed;
end $patch$;
commit;
