-- Use the real worker and its active model, but control the age relative to
-- the place window. A fixed age can cross a vintage-specific adjustment.
create function pg_temp.setup_placement_worker(p_destination text, p_priority boolean default false)
returns void language plpgsql as $$
declare
  baseline record;
  vintage_year integer;
begin
  if not exists (select from public.enrichment_knowledge_versions where status='active') then
    perform public.install_expanded_maturity_knowledge();
  end if;

  -- A root has no inherited vintage adjustments. Exclude all local vintage
  -- profiles too, not just those matching the calendar year of this run.
  select place.canonical_name, p.best_start_age, p.best_end_age
  into strict baseline
  from public.enrichment_place_profiles p
  join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
  join public.enrichment_places place on place.id=p.place_id
  join public.enrichment_place_aliases a on a.place_id=place.id
    and a.normalized_value=private.normalize_wine_reference_text(place.canonical_name)
  where place.parent_id is null and p.wine_color='white'
    and p.best_end_age < p.outer_horizon_age
    and not exists (
      select from public.enrichment_vintage_profiles v
      where v.knowledge_version_id=k.id and v.place_id=place.id and v.wine_color=p.wine_color
    )
    and not exists (
      select from public.enrichment_place_aliases other
      where other.normalized_value=a.normalized_value and other.place_id<>a.place_id
    )
  order by a.normalized_value, place.id
  limit 1;

  -- Inside the optimum, or the first year after it but within the outer horizon.
  vintage_year := extract(year from current_date)::integer -
    case when p_priority then baseline.best_end_age + 1
         else (baseline.best_start_age + baseline.best_end_age) / 2 end;

  insert into auth.users(id,email) values ('af100000-0000-4000-8000-000000000001','placement-review@example.test');
  insert into public.households(id,name) values('af100000-0000-4000-8000-000000000010','Synthetic placement review');
  insert into public.household_members(household_id,user_id,role) values
    ('af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000001','owner');
  insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation) values
    ('af100000-0000-4000-8000-000000000020','af100000-0000-4000-8000-000000000010','Synthetic Cloud','White Ledger',vintage_year,'white',750,baseline.canonical_name),
    ('af100000-0000-4000-8000-000000000021','af100000-0000-4000-8000-000000000010','Synthetic Cloud','Other',vintage_year,'white',750,baseline.canonical_name);
  insert into public.cellars(id,household_id,name) values
    ('af100000-0000-4000-8000-000000000030','af100000-0000-4000-8000-000000000010','Synthetic');
  insert into public.locations(id,household_id,cellar_id,code,storage_purpose,hard_capacity,allowed_formats_ml) values
    ('af100000-0000-4000-8000-000000000040','af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000030','A','aging',null,null),
    ('af100000-0000-4000-8000-000000000041','af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000030',upper(left(p_destination,1)),p_destination,1,array[750]);
  insert into public.holdings(household_id,wine_id,location_id,quantity) values
    ('af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000020','af100000-0000-4000-8000-000000000040',2);
end $$;

create temp view placement_worker_result as
select m.recommendation->>'state' as maturity_state,
       s.recommendation#>>'{move,to_purpose}' as destination,
       (s.recommendation#>>'{move,quantity}')::integer as requested,
       (s.recommendation#>>'{move,possible}')::boolean as possible
from public.wine_enrichment_projections m
join public.wine_enrichment_projections s on s.wine_id=m.wine_id
where m.wine_id='af100000-0000-4000-8000-000000000020'
  and m.projection_type='maturity' and m.status='current'
  and s.projection_type='storage' and s.status='current';
