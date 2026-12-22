// Synthetic catalog metadata for offline release tests. No production state.
export function syntheticDatabase(required) {
  const { migrations, extensions, routines, workerRoutines, definitionHash, dishDefinitionHash } = required
  return structuredClone({ migrations, extensions, routines, workerRoutines, definitionHash, dishDefinitionHash })
}
