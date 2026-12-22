begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select plan(8);
insert into auth.users(id,email) values ('bcd40000-0000-4000-8000-000000000001','facts-owner@example.test');
insert into public.households(id,name) values ('bcd40000-0000-4000-8000-000000000010','Synthetic household');
insert into public.household_members(household_id,user_id,role) values
 ('bcd40000-0000-4000-8000-000000000010','bcd40000-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation) values
 ('bcd40000-0000-4000-8000-000000000020','bcd40000-0000-4000-8000-000000000010','Synthetic Ridge','Silver Path',2022,'white',750,'Imaginary Vale');
insert into public.enrichment_places(id,place_type,canonical_name,country_code) values
 ('bcd40000-0000-4000-8000-000000000030','appellation','Imaginary Vale','FR');
insert into public.enrichment_place_aliases(place_id,alias_value) values
 ('bcd40000-0000-4000-8000-000000000030','Imaginary Vale');
insert into public.enrichment_sources(id,source_key,source_name,source_kind,homepage_url) values
 ('bcd40000-0000-4000-8000-000000000040','synthetic-current-facts','Synthetic facts source','regulatory','https://example.invalid/facts');
insert into public.enrichment_source_policies(id,source_id,policy_version,status,effective_from,terms_checked_on,evidence_url,
 display_right,normalized_storage_right,raw_payload_storage_right,offline_sync_right,retention_right,cross_household_reuse_right)
 values ('bcd40000-0000-4000-8000-000000000041','bcd40000-0000-4000-8000-000000000040',1,'reviewed',current_date-10,current_date,
 'https://example.invalid/terms','allowed','allowed','prohibited','prohibited','allowed','allowed');
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_id,source_record_url,content_mode,claim_type,
 scope_level,place_id,wine_color,claim_value,review_status,reviewed_at)
 values ('bcd40000-0000-4000-8000-000000000042','bcd40000-0000-4000-8000-000000000040',
 'bcd40000-0000-4000-8000-000000000041','synthetic','https://example.invalid/fact','normalized-claim','legal-definition','place',
 'bcd40000-0000-4000-8000-000000000030','white','{"grape_composition":[{"name":"Synthetic cultivar","percentage":null}]}'::jsonb,'reviewed',now());
set local role authenticated;
set local request.jwt.claim.sub='bcd40000-0000-4000-8000-000000000001';
select is(public.get_wine_fact_suggestions('bcd40000-0000-4000-8000-000000000020')#>>'{values,grape_composition,0,name}',
 'Synthetic cultivar','A currently authorized normalized fact is suggested');
reset role;
update public.enrichment_source_policies set display_right='prohibited' where id='bcd40000-0000-4000-8000-000000000041';
set local role authenticated;
select is(public.get_wine_fact_suggestions('bcd40000-0000-4000-8000-000000000020')->>'status','unavailable','Revoked display suppresses the suggestion');
reset role;
update public.enrichment_source_policies set display_right='allowed',normalized_storage_right='prohibited' where id='bcd40000-0000-4000-8000-000000000041';
set local role authenticated;
select is(public.get_wine_fact_suggestions('bcd40000-0000-4000-8000-000000000020')->>'status','unavailable','Revoked normalized reuse suppresses the suggestion');
reset role;
update public.enrichment_source_policies set normalized_storage_right='allowed',retention_right='prohibited' where id='bcd40000-0000-4000-8000-000000000041';
set local role authenticated;
select is(public.get_wine_fact_suggestions('bcd40000-0000-4000-8000-000000000020')->>'status','unavailable','Revoked retention suppresses the suggestion');
reset role;
update public.enrichment_source_policies set retention_right='allowed',cross_household_reuse_right='prohibited' where id='bcd40000-0000-4000-8000-000000000041';
set local role authenticated;
select is(public.get_wine_fact_suggestions('bcd40000-0000-4000-8000-000000000020')->>'status','unavailable','Revoked shared reuse suppresses the suggestion');
reset role;
update public.enrichment_source_policies set cross_household_reuse_right='allowed',effective_to=current_date-1 where id='bcd40000-0000-4000-8000-000000000041';
set local role authenticated;
select is(public.get_wine_fact_suggestions('bcd40000-0000-4000-8000-000000000020')->>'status','unavailable','Expired permission suppresses the suggestion');
reset role;
update public.enrichment_source_policies set effective_to=null,status='retired' where id='bcd40000-0000-4000-8000-000000000041';
set local role authenticated;
select is(public.get_wine_fact_suggestions('bcd40000-0000-4000-8000-000000000020')->>'status','unavailable','A retired policy cannot support a suggestion');
reset role;
update public.enrichment_source_policies set status='reviewed' where id='bcd40000-0000-4000-8000-000000000041';
set local role authenticated;
select is(public.get_wine_fact_suggestions('bcd40000-0000-4000-8000-000000000020')#>>'{values,grape_composition,0,name}',
 'Synthetic cultivar','Restoring the original permission restores the independently valid fact');
select * from finish();
rollback;
