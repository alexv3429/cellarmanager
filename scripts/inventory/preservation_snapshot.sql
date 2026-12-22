-- Synthetic local test only. Compare the single result before and after the
-- 249-to-252 migration. Do not query or export production data with this file.
select jsonb_build_object(
  'wines', (select jsonb_agg(jsonb_build_array(id,household_id,producer,cuvee,vintage,color,format_ml) order by id) from public.wines),
  'holdings', (select jsonb_agg(jsonb_build_array(id,household_id,wine_id,location_id,quantity,revision) order by id) from public.holdings),
  'operations', (select jsonb_agg(jsonb_build_array(id,household_id,device_id,user_id,operation_type,wine_id,source_location_id,destination_location_id,quantity,status) order by id) from public.inventory_operations)
)::text;
