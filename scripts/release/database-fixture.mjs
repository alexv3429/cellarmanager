// Synthetic catalog metadata for offline release tests. No production state.
export function syntheticDatabase(required) {
  const { migrations, extensions, routines, workerRoutines, definitionHash, dishDefinitionHash, restrictedDishTables } = required
  return structuredClone({ migrations, extensions, routines, workerRoutines, definitionHash, dishDefinitionHash,
    dishReferenceAcl: { roles: ["anon", "authenticated", "service_role", "powersync_role"], tables: restrictedDishTables ?? [], violations: [] } })
}
