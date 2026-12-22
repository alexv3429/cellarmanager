begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
do $$begin
 perform public.install_pairing_knowledge();
 perform public.install_expanded_pairing_knowledge();
 perform public.install_refined_pairing_knowledge();
end$$;
insert into auth.users(id,email) values
 ('ba100000-0000-4000-8000-000000000001','author@example.test'),
 ('ba100000-0000-4000-8000-000000000002','peer@example.test'),
 ('ba100000-0000-4000-8000-000000000003','outsider@example.test');
insert into public.households(id,name) values
 ('ba100000-0000-4000-8000-000000000010','Synthetic household'),
 ('ba100000-0000-4000-8000-000000000011','Other household');
insert into public.household_members(household_id,user_id,role) values
 ('ba100000-0000-4000-8000-000000000010','ba100000-0000-4000-8000-000000000001','owner'),
 ('ba100000-0000-4000-8000-000000000010','ba100000-0000-4000-8000-000000000002','member'),
 ('ba100000-0000-4000-8000-000000000011','ba100000-0000-4000-8000-000000000003','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
 ('ba100000-0000-4000-8000-000000000020','ba100000-0000-4000-8000-000000000010','Synthetic North','Hill',2018,'white',750);
insert into public.wine_enrichment_projections(id,household_id,wine_id,knowledge_version_id,projection_type,context_key,method,specificity,confidence,input_fingerprint,recommendation)
select i.id,'ba100000-0000-4000-8000-000000000010','ba100000-0000-4000-8000-000000000020',
 private.enrichment_seed_uuid('knowledge:pairing-v6'),'pairing',i.context,'curated-inference','region',0.8,
 case when i.context='wine-profile' then private.wine_enrichment_input_fingerprint(w) else repeat('b',64) end,i.payload
from (values
 ('ba100000-0000-4000-8000-000000000030'::uuid,'dish:tagged',jsonb_build_object('kind','dish-match','dish_key','salmon-lemon','dinner_member_id','ba100000-0000-4000-8000-000000000001','wine_input_fingerprint',private.recommendation_wine_identity((select w from public.wines w where w.id='ba100000-0000-4000-8000-000000000020')))),
 ('ba100000-0000-4000-8000-000000000031'::uuid,'dish:unknown',jsonb_build_object('kind','dish-match','dish_key','sample')),
 ('ba100000-0000-4000-8000-000000000032'::uuid,'wine-profile',jsonb_build_object('kind','wine-profile'))
) i(id,context,payload) cross join public.wines w where w.id='ba100000-0000-4000-8000-000000000020';
do $$begin perform pg_temp.authorize_synthetic_model_support('ba100000-0000-4000-8000-000000000010'); end$$;
-- The synthetic profile has an independently reviewed place source; the
-- tagged meal result is derived from that profile under the current grant.
insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
 select 'ba100000-0000-4000-8000-000000000032','place',private.pairing_place_signature(w)
 from public.wines w where w.id='ba100000-0000-4000-8000-000000000020';
insert into public.wine_enrichment_projection_feedback(projection_id,household_id,wine_id,reviewed_by,verdict,note) values
 ('ba100000-0000-4000-8000-000000000030','ba100000-0000-4000-8000-000000000010','ba100000-0000-4000-8000-000000000020','ba100000-0000-4000-8000-000000000001','wrong','Private author note'),
 ('ba100000-0000-4000-8000-000000000032','ba100000-0000-4000-8000-000000000010','ba100000-0000-4000-8000-000000000020','ba100000-0000-4000-8000-000000000001','useful','Private shared-profile note');
set local request.jwt.claim.sub='ba100000-0000-4000-8000-000000000001';
insert into private.pairing_meal_inputs(projection_id,profile_projection_id,dish_profile_id,evidence_generation,maturity_version)
 values('ba100000-0000-4000-8000-000000000030','ba100000-0000-4000-8000-000000000032',
   (select d.profile_id from public.enrichment_dish_profiles d join public.enrichment_knowledge_versions k on k.id=d.knowledge_version_id where k.status='active' and d.dish_key='salmon-lemon'),
   private.pairing_evidence_generation('ba100000-0000-4000-8000-000000000010','ba100000-0000-4000-8000-000000000001'),
   private.household_maturity_batch('ba100000-0000-4000-8000-000000000010',array['ba100000-0000-4000-8000-000000000020'::uuid])->0->>'decision_version');
set local role authenticated;
set local request.jwt.claim.sub='ba100000-0000-4000-8000-000000000001';
select is((select count(*) from public.wine_enrichment_projections where id='ba100000-0000-4000-8000-000000000030'),1::bigint,'Author sees own tagged pairing');
select is((select count(*) from public.wine_enrichment_projections where id='ba100000-0000-4000-8000-000000000031'),0::bigint,'Unknown historical pairing is not assigned to author');
select is((select count(*) from public.wine_enrichment_projection_feedback where wine_id='ba100000-0000-4000-8000-000000000020'),2::bigint,'Author sees own feedback on both projection types');
set local request.jwt.claim.sub='ba100000-0000-4000-8000-000000000002';
select is((select count(*) from public.wine_enrichment_projections where id in ('ba100000-0000-4000-8000-000000000030','ba100000-0000-4000-8000-000000000031')),0::bigint,'Peer cannot see another member or unowned pairing');
select is((select count(*) from public.wine_enrichment_projections where id='ba100000-0000-4000-8000-000000000032'),1::bigint,'Wine profile remains visible to a household peer');
select is((select count(*) from public.wine_enrichment_projection_feedback where wine_id='ba100000-0000-4000-8000-000000000020'),0::bigint,'Peer cannot read personal feedback on a shared profile');
select is(public.is_current_model_projection('ba100000-0000-4000-8000-000000000030'),false,'The direct validity helper does not reveal another member result');
select throws_ok($$select public.review_wine_pairing_projection('ba100000-0000-4000-8000-000000000030','useful','unauthorized')$$,'42501',null,'Peer cannot review another member pairing');
select throws_ok($$select public.review_wine_pairing_projection('ba100000-0000-4000-8000-000000000031','useful','unauthorized')$$,'42501',null,'Peer cannot claim unowned pairing');
reset role;
select is((select count(*) from public.wine_enrichment_projections where id='ba100000-0000-4000-8000-000000000031'),1::bigint,'Unknown historical record remains stored');
insert into public.cellars(id,household_id,name) values
 ('ba100000-0000-4000-8000-000000000040','ba100000-0000-4000-8000-000000000010','Synthetic storage');
insert into public.locations(id,household_id,cellar_id,code) values
 ('ba100000-0000-4000-8000-000000000041','ba100000-0000-4000-8000-000000000010','ba100000-0000-4000-8000-000000000040','Z3');
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('ba100000-0000-4000-8000-000000000010','ba100000-0000-4000-8000-000000000020','ba100000-0000-4000-8000-000000000041',2);
update public.wine_enrichment_projections set recommendation=jsonb_build_object('wine_color','white','traits',jsonb_build_object(
 'body',2,'acidity',4,'tannin',1,'sweetness',0,'alcohol',3,'freshness',4,'savory',3,'concentration',2))
where id='ba100000-0000-4000-8000-000000000032';
set local request.jwt.claim.sub='ba100000-0000-4000-8000-000000000001';
set local role authenticated;
do $$declare result jsonb; begin
 result:=public.get_dinner_pairing_suggestions('ba100000-0000-4000-8000-000000000010','salmon-lemon',null,null,null,null,3);
 if result#>>'{suggestions,0,projection_id}' is null then raise exception 'Synthetic result missing: %',result; end if;
 perform set_config('test.pairing_id',result#>>'{suggestions,0,projection_id}',true);
 perform public.review_wine_pairing_projection((result#>>'{suggestions,0,projection_id}')::uuid,'wrong','Old uncertain authorship');
end$$;
select is((select count(*) from public.wine_enrichment_projections where id=current_setting('test.pairing_id')::uuid),0::bigint,
 'A personal verdict immediately invalidates the previously scored result');
select is((select note from public.wine_enrichment_projection_feedback where projection_id=current_setting('test.pairing_id')::uuid),
 'Old uncertain authorship','The author retains the verdict while its old score is withheld');
reset role;
update public.wine_enrichment_projections set recommendation=recommendation-'dinner_member_id'
 where id=current_setting('test.pairing_id')::uuid;
set local role authenticated;
select is((select count(*) from public.wine_enrichment_projections where id=current_setting('test.pairing_id')::uuid),0::bigint,'Previously cached result without author becomes private');
do $$declare result jsonb; begin
 result:=public.get_dinner_pairing_suggestions('ba100000-0000-4000-8000-000000000010','salmon-lemon',null,null,null,null,3);
 perform set_config('test.replacement_id',coalesce(result#>>'{suggestions,0,projection_id}',''),true);
 perform set_config('test.replacement_verdict',coalesce(result#>>'{suggestions,0,feedback_verdict}',''),true);
end$$;
select isnt(current_setting('test.replacement_id'),'','A replacement suggestion exists');
select isnt(current_setting('test.replacement_id'),current_setting('test.pairing_id'),'Dinner recomputes rather than reusing an unowned cached result');
select is(current_setting('test.replacement_verdict'),'','Unowned historical feedback does not affect a new result');
select is((select recommendation->>'dinner_member_id' from public.wine_enrichment_projections where id=current_setting('test.replacement_id')::uuid),'ba100000-0000-4000-8000-000000000001','Replacement belongs to the requesting member');
select lives_ok($$select public.review_wine_pairing_projection(current_setting('test.replacement_id')::uuid,'wrong','Specific to this vintage')$$,'Author can review the current identity');
do $$declare result jsonb; begin
 result:=public.get_dinner_pairing_suggestions('ba100000-0000-4000-8000-000000000010','salmon-lemon',null,null,null,null,3);
 perform set_config('test.calibration_id',coalesce(result#>>'{suggestions,0,projection_id}',''),true);
 perform public.set_member_maturity_calibration(1);
end$$;
select isnt(current_setting('test.calibration_id'),'','A refreshed personal pairing exists before changing calibration');
select is((select count(*) from public.wine_enrichment_projections where id=current_setting('test.calibration_id')::uuid),0::bigint,
 'A changed personal maturity calibration immediately invalidates its old pairing score');
reset role;
update public.wines set vintage=2022 where id='ba100000-0000-4000-8000-000000000020';
set local role authenticated;
select is((select count(*) from public.wine_enrichment_projections where id=current_setting('test.replacement_id')::uuid),0::bigint,'Old personal result is withheld after the identity changes');
select throws_ok($$select public.review_wine_pairing_projection(current_setting('test.replacement_id')::uuid,'useful','old identity')$$,'42501',null,'The old personal result cannot be reviewed as the new vintage');
select is((select note from public.wine_enrichment_projection_feedback where projection_id=current_setting('test.replacement_id')::uuid),'Specific to this vintage','The author retains their old note as history');
reset role;
update public.wine_enrichment_projections p set input_fingerprint=private.wine_enrichment_input_fingerprint(w)
from public.wines w where p.id='ba100000-0000-4000-8000-000000000032' and w.id=p.wine_id;
set local role authenticated;
select is((public.get_dinner_pairing_suggestions('ba100000-0000-4000-8000-000000000010','salmon-lemon',null,null,null,null,3)#>>'{suggestions,0,feedback_verdict}'),null,'A new vintage does not inherit the previous personal verdict');
reset role;
select is((select count(*) from public.wine_enrichment_projections where id=current_setting('test.pairing_id')::uuid),1::bigint,'Unowned result remains stored');
select is((select note from public.wine_enrichment_projection_feedback where projection_id=current_setting('test.pairing_id')::uuid),'Old uncertain authorship','Unowned historical feedback remains stored');
set local request.jwt.claim.sub='ba100000-0000-4000-8000-000000000003';
set local role authenticated;
select is((select count(*) from public.wine_enrichment_projections where wine_id='ba100000-0000-4000-8000-000000000020'),0::bigint,'Another household cannot read any of the projections');
reset role;
select * from finish();
rollback;
