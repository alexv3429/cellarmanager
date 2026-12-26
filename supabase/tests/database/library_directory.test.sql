begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
create function pg_temp.ref(i int) returns uuid language sql immutable as $$
  select ('cd710000-ab31-4000-8100-'||lpad(i::text,12,'0'))::uuid
$$;
insert into auth.users(id,email) values
 (pg_temp.ref(1),'manager@example.test'),(pg_temp.ref(2),'member@example.test'),
 (pg_temp.ref(3),'neighbour@example.test');
insert into public.households(id,name) values (pg_temp.ref(10),'Test'),(pg_temp.ref(11),'Adjacent');
insert into public.household_members(household_id,user_id,role) values
 (pg_temp.ref(10),pg_temp.ref(1),'owner'),(pg_temp.ref(10),pg_temp.ref(2),'member'),
 (pg_temp.ref(11),pg_temp.ref(3),'owner');

-- Three unrelated producers use the same local IDs. Only one documents a
-- two-colour edition. No window, no inferred format, no purchase history.
create temporary table sheets(id integer primary key,d jsonb);
insert into sheets values (1,$sheet${
  "format": "cellarmanager.producer_research",
  "schema_version": "1.2.0",
  "dataset_version": "1.0.0",
  "generated_on": "2026-03-19",
  "language": "fr",
  "status": "draft_for_curator_review",
  "scope": "producer_independent_of_any_household",
  "producer": {
    "id": "massif",
    "name": "Domaine du Méridien",
    "aliases": [
      "Le cadran bleu"
    ],
    "country": "France",
    "region": "Cap des Érables",
    "source_ids": [
      "archive"
    ],
    "name_history": [
      {
        "name": "Mas du Cadran",
        "through_vintage": 2020,
        "source_ids": [
          "archive"
        ]
      }
    ]
  },
  "cuvees": [
    {
      "id": "anse",
      "name": "Deux Anses",
      "aliases": [
        "Les Rochers"
      ],
      "appellation": "Côtes du Ponant",
      "region": "Cap des Érables",
      "color": "other",
      "identity_status": "research_candidate_not_reviewed",
      "name_history": [],
      "source_ids": [
        "archive"
      ],
      "vintage_existence_policy": "never_infer_from_vintage_effect_or_name_history",
      "grape": "Marsanne et clairette",
      "classification_history": [
        {
          "from_year": 2022,
          "classification": "Premier Cru",
          "source_ids": [
            "archive"
          ]
        }
      ]
    }
  ],
  "editions": [
    {
      "cuvee_id": "anse",
      "source_ids": [
        "archive"
      ],
      "status": "produced",
      "vintage": 2019
    },
    {
      "cuvee_id": "anse",
      "source_ids": [
        "archive"
      ],
      "status": "not_produced",
      "vintage": 2021
    },
    {
      "cuvee_id": "anse",
      "source_ids": [
        "archive"
      ],
      "status": "produced",
      "vintage": 2023,
      "traits": {
        "color": "red",
        "sparkling": false,
        "fortification": "none",
        "sweetness": "dry"
      }
    },
    {
      "cuvee_id": "anse",
      "source_ids": [
        "archive"
      ],
      "status": "produced",
      "vintage": 2023,
      "traits": {
        "color": "white",
        "sparkling": true,
        "sweetness": "sweet",
        "fortification": "muted"
      }
    },
    {
      "cuvee_id": "anse",
      "source_ids": [
        "archive"
      ],
      "status": "non_vintage",
      "traits": {
        "color": "orange",
        "sparkling": true,
        "sweetness": "off-dry",
        "fortification": null
      }
    },
    {
      "cuvee_id": "anse",
      "source_ids": [
        "archive"
      ],
      "status": "unknown"
    }
  ],
  "vintage_effects": [],
  "exact_release_calibrations": [],
  "sources": [
    {
      "id": "archive",
      "title": "Catalogue indépendant",
      "url": "https://example.invalid/anses",
      "type": "producer",
      "checked_on": "2026-03-18",
      "reuse": {
        "status": "rights_not_reviewed",
        "store_raw_content": false,
        "normalized_claim_publication": "requires_curator_and_rights_review",
        "pointer_candidate_only": true
      }
    }
  ],
  "import_policy": {
    "canonical_source_of_truth": "cellarmanager_postgresql",
    "review_required": true,
    "no_direct_household_inventory_write": true,
    "no_direct_production_publication": true,
    "release_existence": "never_generate_releases_by_cartesian_product_of_cuvees_and_vintages",
    "unknown_dates": "omit_dates_entirely_rather_than_synthesize_when_uncorroborated"
  }
}$sheet$::jsonb);
insert into sheets
select n, jsonb_set(jsonb_set(d-'editions','{producer}',((d->'producer')-'name_history')||
 jsonb_build_object('name',label,'aliases','[]'::jsonb)),'{cuvees,0}',
 ((d#>'{cuvees,0}')-array['classification_history','grape'])||'{"color":"rose","aliases":[]}'::jsonb)
from sheets cross join (values(2,'Domaine des Flocons'),(3,'Château Fauvette')) v(n,label) where id=1;

set local request.jwt.claim.sub='cd710000-ab31-4000-8100-000000000001';
do $$
declare doc record;
begin
 for doc in select * from sheets order by id desc loop
   perform private.allow_library_document(doc.d,pg_temp.ref(10),array['identity','traits','fact'],
     '{"archive":"https://example.invalid/anses"}','Synthetic, authorized fixture for the directory test only');
   perform public.deposit_library_document(pg_temp.ref(10),'same-label.json',doc.d);
 end loop;
end
$$;
create function pg_temp.find(q text,y int default null) returns setof jsonb language sql stable as $$
 select jsonb_array_elements(public.search_library_directory(pg_temp.ref(10),q,y)->'items')
$$;
create function pg_temp.link(w int) returns jsonb language sql stable as $$
 select public.get_library_link(pg_temp.ref(w))
$$;
create function pg_temp.choose(w int,nv boolean default false) returns jsonb language sql as $$
 select public.set_library_link(pg_temp.ref(w),(j->>'product_id')::uuid,j->>'version','link',
   pg_temp.link(w)->>'token',nv) from pg_temp.find('meridien') j limit 1
$$;
set local role authenticated;
set local request.jwt.claim.sub='cd710000-ab31-4000-8100-000000000002';
select is((select count(distinct j->>'product_id') from pg_temp.find('deux anses') j),3::bigint,'Three homonyms survive');
select is((select count(distinct j->>'product_id') from pg_temp.find('coTES-du ponant') j),3::bigint,'Place search, empty cellar');
select is((select count(*) from pg_temp.find('cadran BLEU',2023)),2::bigint,'An alias reveals two variants');
select is((select j->>'producer' from pg_temp.find('mas du cadran',2019) j),'Mas du Cadran','Period producer name');
select is((select j->>'format_ml' from pg_temp.find('meridien',2019) j),null,'No invented bottle size');
select is((select j->>'classification' from pg_temp.find('meridien',2019) j),null,'No premature promotion');
select is((select j->>'status' from pg_temp.find('meridien',2021) j),'not_produced','Non-production is explicit');
select is((select j->>'status' from pg_temp.find('meridien',2022) j),'unknown','Promotion alone proves no production');
select is((select j->>'classification' from pg_temp.find('meridien',2022) j),'Premier Cru','Classification in effect');
select is((select count(*) from pg_temp.find('rochers 1C',2023)),2::bigint,'Abbreviated classification');
select is((select count(*) from pg_temp.find('rochers 1er cru',2023)),2::bigint,'Ordinal classification');
select is((select count(*) from pg_temp.find('rochers premier cru',2023)),2::bigint,'Full classification');
select is((select j#>>'{traits,sweetness}' from pg_temp.find('meridien',2023) j where j->>'color'='red'),
 'dry','No white traits on red variant');
select ok((select j->'traits' @> '{"sweetness":"sweet","fortification":"muted","sparkling":true}' from
 pg_temp.find('meridien',2023) j where j->>'color'='white'),'White, sweet, sparkling and muted, never inferred lusciously sweet');
select ok((select j#>>'{traits,sources,sparkling,sources,0,title}'='Catalogue indépendant'
 from pg_temp.find('meridien',2023) j where j->>'color'='white'),'Trait source is retained');
select is((select count(*) from pg_temp.find('meridien') j where j->>'status' in ('unknown','non_vintage')),
 2::bigint,'Unknown and explicitly non-vintage are separate');
select throws_ok($$ select public.search_library_directory(pg_temp.ref(10),'meridien',null,30,'old') $$,
 '40001',null,'Incomplete or stale page is never absence');
select throws_ok($$ select public.search_library_directory(pg_temp.ref(11),'meridien') $$,
 '42501',null,'Household access enforced');
reset role;

insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml)
select pg_temp.ref(i),pg_temp.ref(10),'Le Cadran bleu','Deux Anses',vintage,color,750
from (values (21,2023,'white'),(22,2023,'red'),(23,2021,'white'),(24,null,'other'),(25,null,'other'),
 (26,2023,'rose'),(27,2023,'other')) v(i,vintage,color);
insert into private.library_deferred_wines(wine_id,actor)
 select pg_temp.ref(i),pg_temp.ref(1) from generate_series(21,25) i;
set local role authenticated;
select throws_ok('select pg_temp.choose(21)','42501',null,'A member cannot change private identity');
set local request.jwt.claim.sub='cd710000-ab31-4000-8100-000000000001';
select is(pg_temp.link(21)->>'status','deferred','An explicit postponement survives documentary identity');
select is(pg_temp.choose(21)->>'status','linked','An owner links the private label');
select is(pg_temp.link(21)#>>'{traits,sweetness}','sweet','Wine read keeps general sweet');
select is(pg_temp.choose(22)#>>'{traits,sweetness}','dry','Second wine and variant are independent');
select throws_ok('select pg_temp.choose(23)','22023',null,'Disallowed year cannot be linked');
select is(pg_temp.choose(24,true)#>>'{traits,color}','orange','Explicit non-vintage, orange');
select is(pg_temp.link(24)#>>'{traits,non_vintage}','true','Explicit non-vintage is remembered');
select is(pg_temp.choose(25)#>>'{traits,sparkling}',null,'Missing year does not inherit non-vintage traits');
select is(pg_temp.link(26)->>'status','absent','No association with contradictory colour');
select is(pg_temp.link(27)#>>'{traits,fortification}',null,'Unresolved bicolour wine gets neither variant');
select is(public.set_library_link(pg_temp.ref(21),null,null,'detach',pg_temp.link(21)->>'token')->>'status',
 'deferred','Detach is reversible and does not create an alias');
select is(pg_temp.link(21)#>>'{traits,sweetness}',null,'No derived sweetness after detach');
select is(pg_temp.choose(21)->>'status','linked','Relink to the same wine');
select throws_ok($$select public.set_library_link(pg_temp.ref(21),null,null,'detach','obsolete')$$,
 '40001',null,'Reject stale changes');
reset role;
update public.wines set vintage=2021 where id=pg_temp.ref(21);
select is(pg_temp.link(21)->>'status','unavailable','Documented non-production blocks use of the retained product link');
select is((select wine_reference_id from public.wines where id=pg_temp.ref(21)),(pg_temp.link(22)#>>'{product,product_id}')::uuid,
 'A vintage edit retains the confirmed product while incompatible edition details stay unavailable');
select is(pg_temp.link(21)#>>'{traits,sweetness}',null,'No traits retained after incompatible edit');
-- A native FK can also predate the non-production notice.
update public.wines set wine_reference_type='product',wine_reference_id=(pg_temp.link(22)#>>'{product,product_id}')::uuid
 where id=pg_temp.ref(21);
select is(pg_temp.link(21)->>'status','unavailable','Native reference does not override documented non-production');
select is((select count(*) from public.wines where household_id=pg_temp.ref(10)),7::bigint,'No merge or creation on relink');
select is((select count(*) from public.inventory_operations where household_id=pg_temp.ref(10)),0::bigint,'Zero stock events');
select * from finish();
rollback;
