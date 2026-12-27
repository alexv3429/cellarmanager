select jsonb_build_object(
 'holding',(select to_jsonb(h) from public.holdings h where wine_id='bbf00000-0000-4000-8000-000000000020'),
 'operation',(select to_jsonb(o) from public.inventory_operations o where id='bbf00000-0000-4000-8000-000000000060'),
 'allocation',(select to_jsonb(a) from public.bottle_allocations a where id='bbf00000-0000-4000-8000-000000000060'),
 'preference',(select to_jsonb(p) from public.wine_pairing_preferences p where household_id='bbf00000-0000-4000-8000-000000000010'),
 'membership',(select to_jsonb(m) from public.household_members m where household_id='bbf00000-0000-4000-8000-000000000010'),
 'wine',(select to_jsonb(w) from public.wines w where id='bbf00000-0000-4000-8000-000000000020'),
 'versions',(select jsonb_agg(to_jsonb(k) order by version_number) from public.enrichment_knowledge_versions k),
 'policies',(select jsonb_agg(to_jsonb(p) order by id) from public.enrichment_source_policies p),
 'sources',(select jsonb_agg(to_jsonb(s) order by id) from public.enrichment_sources s),
 'profiles',(select jsonb_agg(to_jsonb(p) order by id) from public.enrichment_profiles p),
 'evidence',(select jsonb_agg(to_jsonb(e) order by id) from public.enrichment_evidence e),
 'evidence_links',(select jsonb_agg(to_jsonb(l) order by profile_id,evidence_id) from public.enrichment_profile_evidence l)
)::text;
