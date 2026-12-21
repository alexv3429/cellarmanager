# Produire une fiche de domaine pour la bibliothèque

Utiliser le [schéma producteur 1.2.0](schemas/producer_exchange_v1_2.schema.json)
et son [exemple minimal fictif](examples/producer-research-1.2.json). Cet exemple
montre un rosé effervescent demi-sec dont le millésime est attesté. Son format,
sa fortification et ses dates de consommation restent inconnus. Le domaine,
l’appellation et l’URL d’exemple sont à remplacer intégralement.

Dans **Bibliothèque → Déposer des fiches**, chaque fichier est indépendant.
Un même dépôt peut mélanger les producteurs
[1.1.0](schemas/producer_exchange_v1.schema.json) et 1.2.0 et les
[lieux 1.0.0](schemas/place_exchange_v1.schema.json). La fiche reste un
brouillon. L’activation des informations dépend des
[droits du destinataire et des sources vérifiées](library-deposit-rights.md).
Une règle préalable peut couvrir les apports d’un émetteur habilité.
Chaque révision est contrôlée séparément. Modifier le JSON ne confère
aucun droit. Le dépôt préserve le stock.

## Modèle de demande à ChatGPT

Joindre le schéma 1.2.0 et l’exemple minimal. Remplacer les deux indications
entre crochets. Pour une révision, joindre également le brouillon précédent
si son partage est permis. Ne transmettre aucune donnée de cave.

> Prépare un fichier JSON par producteur pour [domaine et zone], sur
> [périmètre souhaité]. Respecte exactement le schéma
> `cellarmanager.producer_research` 1.2.0 fourni. L’exemple illustre le format
> uniquement. Écarte toutes ses données. Garde le statut de brouillon, les
> restrictions de réutilisation et les règles d’import. Pour une correction,
> conserve les identités et incrémente `dataset_version`. Indique la vraie
> date de préparation dans `generated_on`.
>
> Ne retiens que les informations vérifiables. Utilise des identifiants
> locaux uniques et enregistre chaque source consultée dans `sources`, avec
> intitulé, adresse HTTPS exacte et vraie date de consultation. Cite les
> sources pertinentes sur chaque objet, y compris les périodes, les éditions
> et les plats. Vérifie tous les renvois dans les deux sens et la concordance
> des URL. Reformule brièvement les faits. N’inclus aucun texte brut issu
> d’une source, aucune information privée et aucune autorisation supposée.
> Si un champ obligatoire reste invérifiable, signale la lacune hors du
> fichier au lieu d’inventer une donnée ou un lien.
>
> Ne crée une édition datée que si une source établit la production de cette
> cuvée cette année-là ou en documente explicitement l’absence. Préserve
> l’incertitude, les vins non millésimés et les variantes. N’attribue jamais
> de contenance par défaut. Consigne séparément les caractéristiques
> étayées, à la bonne portée. Une indication de douceur ne prouve pas qu’un
> vin soit liquoreux. Limite les noms historiques et les classements à leurs
> périodes documentées. Ne déduis aucun millésime d’un historique de nom,
> d’un commentaire météorologique ou d’une liste d’années.
>
> Distingue les faits, les conseils publiés et les estimations. Garde les
> bornes ouvertes et les formats d’origine. N’invente ni premier essai ni
> optimum. Conserve les avis divergents avec leur provenance. Si aucun
> calibrage complet n’est étayé, laisse `exact_release_calibrations` vide.
> Contrôle le schéma, les renvois et l’ordre des dates avant remise.

## Comment renseigner une édition

Dans `editions[]`, `cuvee_id` renvoie à `cuvees[].id` dans le même fichier.
`source_ids` est toujours requis. Le statut fixe la présence de l’année.

| `status` | Sens | `vintage` | `format_ml` |
| --- | --- | --- | --- |
| `produced` | Production attestée | Requis | Si prouvé |
| `not_produced` | Non-production attestée | Requis | Interdit, comme `traits` |
| `unknown` | Année inconnue | Absent | Si prouvé |
| `non_vintage` | Vin explicitement non millésimé | Absent | Si prouvé |

Une cuvée sans renseignement sur la production peut rester seule. Les
informations propres à une édition non millésimée restent liées à cette
édition. Les caractéristiques d’une année inconnue ne sont pas projetées
sur les autres années. Une édition peut porter `name` et `classification`.
Pour une évolution plus longue, utiliser `producer.name_history[]` ou
`cuvees[].name_history[]` avec `from_vintage` et `through_vintage`, et
`cuvees[].classification_history[]` avec `from_year` et, si connu, `to_year`.
Chaque période a ses propres `source_ids`.

### Caractéristiques cumulables

Utiliser `traits` sur la cuvée pour une propriété durable, ou sur l’édition
pour une propriété particulière. Chaque axe peut être absent ou `null`.
Les sources sont celles de l’objet qui porte les caractéristiques. Si elles
diffèrent entre deux apports, isoler les assertions dans des révisions
distinctes pour conserver leur provenance.

| Champ | Valeurs connues |
| --- | --- |
| `color` | `red`, `white`, `rose`, `orange` |
| `sparkling` | `true` pour effervescent, `false` pour tranquille attesté |
| `sweetness` | `bone-dry`, `dry`, `off-dry` (demi-sec), `medium-sweet` (moelleux), `sweet` (doux), `liquoreux` (explicitement établi) |
| `fortification` | `none` (absence établie), `fortified`, `muted` (muté) |

Le champ historique obligatoire `cuvees[].color` reprend la couleur connue
ou `other` si elle est inconnue. Les anciennes catégories `sparkling`,
`sweet` et `fortified` renseignent leur axe respectif. Elles ne fixent
aucune couleur de liquide. Une propriété absente ne vaut jamais `false`.

## Référence historique du circuit de revue 1.1.0

Les indications suivantes décrivent le format précédent et son outil de
revue en lecture seule. Cet outil en ligne de commande reste limité à la
version 1.1.0. Pour les deux versions, le dépôt de la bibliothèque applique
les contrôles serveur et les règles de partage décrits ci-dessus.

The original review tool accepts one independent versioned JSON file per producer for research review only.

The normative machine-readable specification is [producer_exchange_v1.schema.json](schemas/producer_exchange_v1.schema.json) (JSON Schema Draft 2020-12). The previous Burgaud ZIP format (`cellarmanager.research.domaine.v1`) and its inlined relative cuvée ages are **retired**. Any earlier Burgaud file using `schema_version: 1.0.0` needs explicit migration to `1.1.0`; renaming the envelope alone is insufficient.

Start another producer from the [copyable JSON template](examples/producer-research-template.json).
Replace every `REPLACE` value and the `example.invalid` URL with verified
producer-specific information, update `generated_on`, and add sources to the
registry before referring to their IDs. The template deliberately has no
vintage effects or exact-release dates: add a release only when a source
actually identifies that cuvée, vintage, and bottle size. Record its proposed
three dates, rationale, confidence, and separate source support under
`exact_release_calibrations`; do not generate every cuvée/vintage combination.
Keep `status: draft_for_curator_review` and each proposal
`review_status: candidate_not_approved`. A technical validation pass is not
evidence or permission to publish.

## Data layers

- `producer` and `cuvees`: names, aliases, canonicalization *hints*, appellation, region, colour, and sourced name history with optional vintage bounds. Names and vintage effects **never imply production**.
- `vintage_effects`: source-linked producer-specific, colour-scoped context without mass-generated release years.
- `exact_release_calibrations`: named cuvée, vintage, mandatory **`format_ml`**, named-vintage release-existence evidence, and three independently **proposed** calendar years under `proposal`. Each proposal includes rationale, confidence, supporting sources, milestone support and `candidate_not_approved`. The year order is first trial <= optimum start <= optimum end. Existence evidence and precise dates are distinct claims.
- `external_drinking_observations`: original published advice and **mandatory `format_ml`**, without relabeling a critic's general window as three optimum milestones. Magnum 1500 ml cannot automatically substantiate a 750 ml calibration.
- `structure_profiles`: source-linked structural estimates, separate from dates.
- `pairing_profiles`: source IDs on **both the whole profile and each dish hypothesis**; required `hypothesis_basis`/`evidence_basis` distinguish inferred structural matches from documented (still unreviewed) source pairings. A producer style description is not an actual tasted food pairing.
- `sources`: HTTPS pointers with source-rights status; rights unknown until independently reviewed.
- `source_discrepancies` and `research_gaps`: unresolved conflicts, without invented dates.

Unknown data remain absent. Local IDs are not CellarManager UUIDs. The JSON is the source of truth; CSV files are optional generated human review views.

## Validation and review are separate

The Node validator is part of the repository's existing `npm run drinking-window:test` suite. It checks the complete JSON Schema as well as cross-references and ordered dates; no Python `jsonschema` package is required:

```sh
node scripts/drinking_window/producer_research_package.mjs /private/research/producer.json
node scripts/drinking_window/producer_research_package.mjs /private/research/producer.json --review-all
node scripts/drinking_window/producer_research_package.mjs /private/research/producer.json morgon_james 2022 2025,2028,2035 750
npm run drinking-window:test
```

`--review-all` produces a read-only review packet for every explicitly named cuvée/vintage/size calibration. It shows the proposal, separate release-existence and date-source pointers, same-size external observations, and a count of observations for other sizes. It does **not** submit or stage anything in Supabase. Keep producer files and review packets private until their source rights have been checked.

Passing validation is **not** evidence that an individual source supports its stated claim. Curators must still verify actual source content, identity, package size, source rights and competing calendar advice. Do not import any `candidate_not_approved` proposal into effective advice.

### James 2022

The Burgaud research prototype has an unapproved 750 ml James 2022 proposal of **2026 / 2030–2038**. Earlier research proposed **2026 / 2032–2042**, and a regional pilot **2025 / 2028–2035**. These are conflicting estimates, **not** three source-attested milestones. A Vinatis 750 ml page reports its own horizon, while a separate 1500 ml merchant listing reports another range. Distinguish these by package size and preserve source scope. No date becomes active from this exchange.

## Safe integration boundary

The legacy validator only produces review material. The database retains the canonical identities, source permissions and separately approved publications.

Schema version `1.1.0` is intentionally incompatible with `1.0.0` because it requires bottle size and food-pairing provenance. Dataset versions evolve independently (the current local Burgaud revision is `1.0.2`).
