/** Detect possible workflow language without changing or interpreting the recorded text.
 * This is an advisory only: a match can be a false positive, and a missing match
 * does not prove that the wording is suitable for publication.
 */
export function mayContainWorkflowStatus(value: string): boolean {
  return /(?:toujours\s+candidats?|non\s+validé(?:e|s|es)?|à\s+(?:vérifier|valider|approuver)|avant.{0,50}(?:publi|valid|approb)|before.{0,50}(?:publi|approv)|requires?\s+.{0,80}(?:review|approv)|pending.{0,40}(?:review|approv)|not\s+(?:reviewed|approved))/iu.test(value)
}
