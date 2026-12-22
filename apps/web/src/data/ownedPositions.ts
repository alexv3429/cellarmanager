import { stockCheckpoints } from "./stockCheckpoints"

// Confirmed reads for members, exports and statistics. The original slot
// identifies an allocation even when that bottle no longer occupies it.
// A HOLD is already present in holdings and must never be added again.
export const ownedPositions = `
  with ${stockCheckpoints(false)}
  select household_id, wine_id, location_id,
    sum(physical) as physical_quantity, sum(held) as held_quantity,
    sum(away) as away_quantity, sum(travel) as transit_quantity,
    sum(physical - held) as available_quantity, sum(physical + away + travel) as quantity
  from (
    select household_id, wine_id, location_id, quantity as physical,
      coalesce(held_quantity, 0) as held, 0 as away, 0 as travel
    from stock_positions where quantity > 0
    union all
    select household_id, wine_id, source_location_id, 0, 0,
      case when kind = 'TAKE_OUT' then quantity else 0 end,
      case when kind = 'DEPART' then quantity else 0 end
    from stock_allocations where kind in ('TAKE_OUT', 'DEPART') and quantity > 0
  )
  group by household_id, wine_id, location_id
`
