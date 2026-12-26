// A receipt and its affected balances can arrive in either order. The shared
// inventory projection keeps these operations pending until the entire stock
// snapshot is coherent, including movements of other wines into a destination.
export function placementStockUnsettled(stock: {
  pendingOperations: readonly unknown[]
  holdings: readonly { recheck_required?: boolean; pending_operation_count?: number }[]
}): boolean {
  return stock.pendingOperations.length > 0 || stock.holdings.some((row) => row.recheck_required || (row.pending_operation_count ?? 0) > 0)
}
