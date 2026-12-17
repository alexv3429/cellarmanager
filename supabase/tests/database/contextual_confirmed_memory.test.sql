begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();

insert into auth.users(id,email) values
 ('9a420000-0000-4000-8000-000000000001','context-owner@example.test');
insert into public.households(id,name) values
 ('9a420000-0000-4000-8000-000000000010','Context household'),
 ('9a420000-0000-4000-8000-000000000011','Other household');
insert into public.household_members(household_id,user_id,role) values
 ('9a420000-0000-4000-8000-000000000010','9a420000-0000-4000-8000-000000000001','owner'),
 ('9a420000-0000-4000-8000-000000000011','9a420000-0000-4000-8000-000000000001','owner');
insert into public.enrichment_places(id,place_type,canonical_name,country_code) values
 ('9a420000-0000-4000-8000-000000000020','region','Synthetic North','FR');
insert into public.enrichment_places(id,place_type,canonical_name,country_code,parent_id) values
 ('9a420000-0000-4000-8000-000000000021','appellation','Synthetic Valley Premier Cru','FR',
  '9a420000-0000-4000-8000-000000000020');
insert into private.household_region_identity_links(household_id,source_area,region_id,decided_by) values
 ('9a420000-0000-4000-8000-000000000010','nord local','9a420000-0000-4000-8000-000000000020','9a420000-0000-4000-8000-000000000001'),
 ('9a420000-0000-4000-8000-000000000010','north local','9a420000-0000-4000-8000-000000000020','9a420000-0000-4000-8000-000000000001');
insert into private.household_appellation_identity_links(household_id,source_area,source_appellation,appellation_id,decided_by) values
 ('9a420000-0000-4000-8000-000000000010','nord local','vallee locale 1c','9a420000-0000-4000-8000-000000000021','9a420000-0000-4000-8000-000000000001'),
 ('9a420000-0000-4000-8000-000000000010','north local','local valley premier cru','9a420000-0000-4000-8000-000000000021','9a420000-0000-4000-8000-000000000001');
insert into public.wine_reference_entities(id,entity_type) values
 ('9a420000-0000-4000-8000-000000000030','producer'),
 ('9a420000-0000-4000-8000-000000000031','product'),
 ('9a420000-0000-4000-8000-000000000032','product'),
 ('9a420000-0000-4000-8000-000000000033','release');
insert into public.wine_reference_producers(id,canonical_name) values
 ('9a420000-0000-4000-8000-000000000030','Synthetic Estate Celestial');
insert into public.wine_reference_products(id,producer_id,canonical_name) values
 ('9a420000-0000-4000-8000-000000000031','9a420000-0000-4000-8000-000000000030','Synthetic Reference Alpha'),
 ('9a420000-0000-4000-8000-000000000032','9a420000-0000-4000-8000-000000000030','Synthetic Reference Beta');
insert into public.wine_reference_releases(id,product_id,vintage_year) values
 ('9a420000-0000-4000-8000-000000000033','9a420000-0000-4000-8000-000000000031',2022);
insert into public.wine_reference_household_producer_preferences(
 household_id,source_producer_normalized,source_producer_text,producer_id,decided_by) values
 ('9a420000-0000-4000-8000-000000000010','local estate','Local Estate','9a420000-0000-4000-8000-000000000030','9a420000-0000-4000-8000-000000000001'),
 ('9a420000-0000-4000-8000-000000000010','domaine local','Domaine Local','9a420000-0000-4000-8000-000000000030','9a420000-0000-4000-8000-000000000001'),
 ('9a420000-0000-4000-8000-000000000011','local estate','Local Estate','9a420000-0000-4000-8000-000000000030','9a420000-0000-4000-8000-000000000001');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,wine_reference_type,wine_reference_id) values
 ('9a420000-0000-4000-8000-000000000040','9a420000-0000-4000-8000-000000000010','Domaine Local','Mystere',2019,'red','Nord local','Vallee locale 1C','product','9a420000-0000-4000-8000-000000000031'),
 ('9a420000-0000-4000-8000-000000000041','9a420000-0000-4000-8000-000000000010','Local Estate','Mystere',2022,'red','North local','Local Valley Premier Cru',null,null),
 ('9a420000-0000-4000-8000-000000000042','9a420000-0000-4000-8000-000000000011','Local Estate','Mystere',2022,'red','North local','Local Valley Premier Cru',null,null),
 ('9a420000-0000-4000-8000-000000000043','9a420000-0000-4000-8000-000000000010','Local Estate','Mystere',2022,'white','North local','Local Valley Premier Cru',null,null);
insert into public.wine_reference_match_decisions(household_id,wine_id,source_fingerprint,source_snapshot,
 source_key,identifier_scheme,identifier_value,decision,reference_id,reference_type,candidate_snapshot,decided_by)
select w.household_id,w.id,private.wine_reference_source_fingerprint(w),'{}'::jsonb,'liv-ex-lwin','LWIN7','1234567',
 'confirmed',w.wine_reference_id,w.wine_reference_type,'{}'::jsonb,'9a420000-0000-4000-8000-000000000001'
from public.wines w where w.id='9a420000-0000-4000-8000-000000000040';

select is((select l.product_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041'),
 '9a420000-0000-4000-8000-000000000031'::uuid,
 'A confirmed producer and cuvée are reused across local producer, region and appellation spellings');
select is((select l.release_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041'),
 '9a420000-0000-4000-8000-000000000033'::uuid,
 'Only the unique release for the target vintage is reused');
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000042' and l.product_id is not null),0::bigint,
 'A household decision does not cross into another household');
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000043' and l.product_id is not null),0::bigint,
 'A conflicting colour never reuses the decision');
select is((select wine_reference_id from public.wines where id='9a420000-0000-4000-8000-000000000041'),null::uuid,
 'A read-through match never rewrites the wine');
select is((select count(*) from public.wine_reference_aliases where alias_value in ('Local Estate','Domaine Local')),0::bigint,
 'Personal producer spellings do not become global aliases');
select ok(not has_function_privilege('authenticated',
 'private.drinking_window_contextual_confirmed_sibling(public.wines,uuid)','execute'),
 'The household memory helper cannot be called as an unrestricted RPC');
select ok(not has_function_privilege('authenticated',
 'private.common_library_import_context_match(uuid,text,text,integer,text,integer,text,text)','execute'),
 'The transient import resolver remains private behind the authorized preview');
set local request.jwt.claim.sub='9a420000-0000-4000-8000-000000000001';
set local role authenticated;
select is(public.preview_common_library_import_matches('9a420000-0000-4000-8000-000000000010',
 '[{"record_number":1,"producer":"Domaine Local","cuvee":"Mystere","vintage":2022,"color":"red","format_ml":750,"area":"Nord local","appellation":"Vallee locale 1C"}]'::jsonb)#>>'{0,candidate_wine_ids,0}',
 '9a420000-0000-4000-8000-000000000041',
 'A future import reuses the same household producer and cuvée context');
reset role;

insert into private.household_cuvee_identity_links(household_id,source_producer,source_cuvee,source_appellation,
 source_color,first_vintage,last_vintage,producer_id,product_id,decided_by) values
 ('9a420000-0000-4000-8000-000000000010','domaine local','mystere','vallee locale 1c','red',2018,2023,
 '9a420000-0000-4000-8000-000000000030','9a420000-0000-4000-8000-000000000031','9a420000-0000-4000-8000-000000000001');
update public.wines set wine_reference_type=null,wine_reference_id=null where id='9a420000-0000-4000-8000-000000000040';
select is((select l.product_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041'), '9a420000-0000-4000-8000-000000000031'::uuid,
 'A bounded household cuvée mapping is reused across known producer and appellation spellings without a linked sibling');
set local role authenticated;
select is(public.preview_common_library_import_matches('9a420000-0000-4000-8000-000000000010',
 '[{"record_number":1,"producer":"Domaine Local","cuvee":"Mystere","vintage":2022,"color":"red","format_ml":750,"area":"Nord local","appellation":"Vallee locale 1C"}]'::jsonb)#>>'{0,candidate_wine_ids,0}',
 '9a420000-0000-4000-8000-000000000041',
 'A future import also reuses the bounded household mapping without a linked sibling');
reset role;
insert into public.wine_reference_household_producer_preferences(household_id,source_producer_normalized,
 source_producer_text,producer_id,decided_by) values
 ('9a420000-0000-4000-8000-000000000010','third estate','Third Estate','9a420000-0000-4000-8000-000000000030','9a420000-0000-4000-8000-000000000001');
insert into private.household_cuvee_identity_links(household_id,source_producer,source_cuvee,source_appellation,
 source_color,first_vintage,last_vintage,producer_id,product_id,decided_by) values
 ('9a420000-0000-4000-8000-000000000010','third estate','mystere','vallee locale 1c','red',2018,2023,
 '9a420000-0000-4000-8000-000000000030','9a420000-0000-4000-8000-000000000032','9a420000-0000-4000-8000-000000000001');
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041' and l.product_id is not null),0::bigint,
 'Conflicting bounded household mappings across producer variants remain ambiguous');
delete from private.household_cuvee_identity_links where household_id='9a420000-0000-4000-8000-000000000010';
update public.wines set wine_reference_type='product',wine_reference_id='9a420000-0000-4000-8000-000000000031'
 where id='9a420000-0000-4000-8000-000000000040';

update public.wine_reference_match_decisions set source_fingerprint='00000000000000000000000000000000'
 where wine_id='9a420000-0000-4000-8000-000000000040';
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041' and l.product_id is not null),0::bigint,
 'An obsolete source fingerprint cannot establish a new contextual match');
update public.wine_reference_match_decisions d set source_fingerprint=private.wine_reference_source_fingerprint(w)
 from public.wines w where d.wine_id=w.id and w.id='9a420000-0000-4000-8000-000000000040';

insert into private.household_cuvee_identity_links(household_id,source_producer,source_cuvee,source_appellation,
 source_color,first_vintage,last_vintage,producer_id,product_id,decided_by) values
 ('9a420000-0000-4000-8000-000000000010','domaine local','mystere','local valley premier cru','red',2015,2020,
 '9a420000-0000-4000-8000-000000000030','9a420000-0000-4000-8000-000000000031','9a420000-0000-4000-8000-000000000001');
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041' and l.product_id is not null),0::bigint,
 'A vintage-bounded private mapping is not widened by a sibling confirmation');
delete from private.household_cuvee_identity_links where household_id='9a420000-0000-4000-8000-000000000010';

insert into private.household_appellation_identity_links(household_id,source_area,source_appellation,appellation_id,decided_by) values
 ('9a420000-0000-4000-8000-000000000010','north local','local valley grand cru','9a420000-0000-4000-8000-000000000021','9a420000-0000-4000-8000-000000000001');
update public.wines set appellation='Local Valley Grand Cru' where id='9a420000-0000-4000-8000-000000000041';
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041' and l.product_id is not null),0::bigint,
 'A Grand Cru / Premier Cru contradiction overrides an apparent place match');
update public.wines set appellation='Local Valley Premier Cru' where id='9a420000-0000-4000-8000-000000000041';
update public.wines set classification='Grand Cru' where id='9a420000-0000-4000-8000-000000000041';
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041' and l.product_id is not null),0::bigint,
 'An explicit classification field also blocks a conflicting private association');
update public.wines set classification=null where id='9a420000-0000-4000-8000-000000000041';

insert into private.household_wine_identity_decisions(household_id,wine_id,source_fingerprint,source_snapshot,action,decided_by)
select w.household_id,w.id,private.wine_reference_source_fingerprint(w),'{}'::jsonb,'remove',
 '9a420000-0000-4000-8000-000000000001' from public.wines w where w.id='9a420000-0000-4000-8000-000000000041';
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041' and l.product_id is not null),0::bigint,
 'A deliberate removal remains authoritative for the target wine');
delete from private.household_wine_identity_decisions where wine_id='9a420000-0000-4000-8000-000000000041';

-- A second confirmed product with the same context makes the result
-- ambiguous, even though each individual confirmation remains intact.
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,wine_reference_type,wine_reference_id) values
 ('9a420000-0000-4000-8000-000000000044','9a420000-0000-4000-8000-000000000010','Domaine Local','Mystere',2020,'red','Nord local','Vallee locale 1C','product','9a420000-0000-4000-8000-000000000032');
insert into private.household_wine_identity_decisions(household_id,wine_id,source_fingerprint,source_snapshot,
 reference_id,reference_type,action,decided_by)
select w.household_id,w.id,private.wine_reference_source_fingerprint(w),'{}'::jsonb,w.wine_reference_id,
 w.wine_reference_type,'link','9a420000-0000-4000-8000-000000000001'
from public.wines w where w.id='9a420000-0000-4000-8000-000000000044';
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041' and l.product_id is not null),0::bigint,
 'Conflicting confirmed products do not produce an automatic association');

insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,wine_reference_type,wine_reference_id) values
 ('9a420000-0000-4000-8000-000000000045','9a420000-0000-4000-8000-000000000010','Local Estate','Mystere',2020,'red','North local','Local Valley Premier Cru','product','9a420000-0000-4000-8000-000000000031');
insert into public.wine_reference_match_decisions(household_id,wine_id,source_fingerprint,source_snapshot,
 source_key,identifier_scheme,identifier_value,decision,reference_id,reference_type,candidate_snapshot,decided_by)
select w.household_id,w.id,private.wine_reference_source_fingerprint(w),'{}'::jsonb,'liv-ex-lwin','LWIN7','1234567',
 'confirmed',w.wine_reference_id,w.wine_reference_type,'{}'::jsonb,'9a420000-0000-4000-8000-000000000001'
from public.wines w where w.id='9a420000-0000-4000-8000-000000000045';
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041' and l.product_id is not null),0::bigint,
 'An exact-spelling sibling cannot hide a conflicting confirmed producer variant');
insert into private.household_cuvee_identity_links(household_id,source_producer,source_cuvee,source_appellation,
 source_color,first_vintage,last_vintage,producer_id,product_id,decided_by) values
 ('9a420000-0000-4000-8000-000000000010','local estate','mystere','local valley premier cru','red',2022,2022,
 '9a420000-0000-4000-8000-000000000030','9a420000-0000-4000-8000-000000000031','9a420000-0000-4000-8000-000000000001');
select is((select l.product_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041'),
 '9a420000-0000-4000-8000-000000000031'::uuid,
 'An explicit vintage-bounded household cuvée choice retains priority over inferred siblings');
delete from private.household_cuvee_identity_links where household_id='9a420000-0000-4000-8000-000000000010';
delete from private.household_wine_identity_decisions where wine_id='9a420000-0000-4000-8000-000000000044';
update public.wines set wine_reference_id=null,wine_reference_type=null where id='9a420000-0000-4000-8000-000000000044';
insert into private.household_wine_identity_decisions(household_id,wine_id,source_fingerprint,source_snapshot,action,decided_by)
select w.household_id,w.id,private.wine_reference_source_fingerprint(w),'{}'::jsonb,'remove',
 '9a420000-0000-4000-8000-000000000001' from public.wines w where w.id='9a420000-0000-4000-8000-000000000041';
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a420000-0000-4000-8000-000000000041' and l.product_id is not null),0::bigint,
 'A deliberate removal also overrides an exact-spelling sibling inference');

select * from finish();
rollback;
