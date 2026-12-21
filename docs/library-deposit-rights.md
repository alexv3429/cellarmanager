# Bibliothèque · Droits et corrections d’une fiche

Le membre choisit ses fichiers dans **Bibliothèque → Déposer des fiches**.
Le serveur contrôle chaque [fiche](producer-research-format.md) dans une
transaction indépendante. Une coupure après acceptation se résout en rejouant
le fichier. Le déposant retrouve son reçu, y compris si le fichier a changé
de nom. Les autres membres du foyer ne voient ni ses reçus ni son brouillon.
Le dépôt n’appelle aucun service externe.

## Ce que décide le serveur

| État du reçu | Conséquence |
| --- | --- |
| `invalid` | Le serveur garde le motif et les éléments utiles au suivi. Le document refusé n’entre pas dans l’archive. |
| `private` | Le brouillon recevable reste dans l’archive privée. Aucune information de cette révision n’est diffusée à ce foyer. |
| `pending` | Une autorisation existe mais son traitement reste à terminer. |
| `partial` | Seule une partie de la fiche a pu être communiquée. |
| `shared` | Des informations autorisées ont été intégrées. Le reçu ne garantit ni une bouteille présente ni un changement des conseils. |

Le bouton **Déposer la fiche corrigée** associe la nouvelle tentative au
reçu choisi, y compris si le fichier est illisible ou renommé. Seule la
dernière tentative non résolue de cette chaîne demande une action. Les
octets illisibles ne sont pas transmis. La file locale conserve un identifiant
de tentative et la cible du correctif jusqu’à l’accusé de réception.

Une fiche valide peut clore le rappel d’une source manquante même sans
droit de partage. Le serveur recherche le même déposant dans le même foyer,
la même rubrique et la même cible, avec une source du domaine ou du lieu
en commun. Changer les identifiants locaux est permis. Omettre l’édition
concernée, rejouer un ancien reçu ou déposer une version ou une date plus
ancienne ne résout rien. Si le correctif arrive en premier, une version ou
une date strictement plus récente permet de reconnaître le fichier périmé.
Mettre un point de côté reste réversible. Les avis contradictoires sont
consultables sans action demandée au déposant.

## Décision de partage

La migration ne crée aucune autorisation. La politique de dépôt s’ajoute
aux publications et attestations antérieures, qui gardent leurs propres
conditions. En l’absence de décision indépendante, un nouveau brouillon
ChatGPT ne produira aucun résultat commun. La personne habilitée doit
vérifier le contenu, la portée, la possibilité de réutiliser les informations
normalisées et, le cas échéant, les validations individuelles requises.
Elle conserve une référence à la preuve. L’archive reçoit des métadonnées,
des descriptions synthétiques et des pointeurs, jamais de copie des pages.

Deux chemins conduisent au même registre. Une règle de cercle peut couvrir
une série de futurs apports éditoriaux d’un émetteur habilité. Une décision
individuelle reste possible pour une révision vérifiée, notamment si les
droits l’exigent. Elle prime sur toute règle, y compris après son retrait.

Chaque décision porte sur **une révision exacte, un foyer, des catégories et
des sources vérifiées**. Elle s’applique à tous les éléments compatibles
de la fiche. Pour deux foyers, enregistrer deux décisions. Le statut reçu,
un rôle déclaré dans le document, sa confiance ou une URL plausible ne
confèrent aucun privilège. La vérification des sources est indépendante
du fichier. Le serveur compare les identifiants locaux et les URL HTTPS
exactes à la liste vérifiée, et écarte les sources marquées `restricted`.

| Catégorie | Portée |
| --- | --- |
| `identity` (obligatoire) | Identités, libellés, lieux, classements, catégorie historique de cuvée et éditions explicitement attestées |
| `traits` | Axes documentés sur la cuvée ou l’édition, dont couleur et sucrosité |
| `fact` | Descriptions, faits de lieu, profils structurels, hypothèses d’accord et données de service avec leur provenance |
| `window` | Observations de consommation et estimations par cuvée, millésime et format |

Les profils conservent leur nature éditoriale. Un droit de diffusion
n’approuve pas une estimation comme un fait. Chaque plat doit également
avoir des sources autorisées. Le classement d’un plat dépend ensuite des
informations que le moteur sait exploiter. Les groupes de garde de lieux et
les simples commentaires de millésime restent archivés, sans créer
d’édition ni de calendrier de cuvée.

### Opérations réservées au propriétaire de la base

Ces exemples utilisent des **variables psql** renseignées par l’opérateur
dans un environnement autorisé. Les fonctions privées ne sont accessibles
ni au membre, ni au client de synchronisation, ni au rôle applicatif de
service. La procédure ne nécessite aucune clé dans le navigateur.

#### Une règle avant la réception

Réserver ce chemin à un compte identifié comme l’auteur ou le mandataire
éditorial des contributions qu’il fournit pour ce périmètre. Avant toute
activation, le responsable vérifie hors du fichier l’identité et le mandat
de l’émetteur, les références du registre, les droits de réutilisation et la
décision de curation applicable à toutes les projections définies. L’émetteur
doit savoir que ses dépôts recevables dans ce périmètre alimenteront le
foyer. Si le compte sert à déposer des brouillons tiers sans ce mandat, ou si
le contrôle de chaque identité est obligatoire, garder le chemin individuel.

Une commande de configuration couvre plusieurs références. `perimetre`
est un tableau JSON de tuples exacts, chacun associant une source à son
sujet. Exemple fictif pour un catalogue de producteur et un atlas régional
dont le même émetteur aurait la charge.

```json
[
  {"schema":"1.2.0","kind":"producer","name":"Clos de la Dune","country":"France",
   "region":"Rives","title":"Registre des sorties","type":"producer","url":"https://example.invalid/registre"},
  {"schema":"1.0.0","kind":"region","name":"Rives","country":"FR",
   "title":"Atlas des Rives","url":"https://example.invalid/atlas"}
]
```

`producer` accepte les schémas 1.1.0 et 1.2.0. Une appellation 1.0.0
(`appellation`) exige aussi la région parente. La commande suivante
retire les profils et les textes de la liste automatisable, car ils
requièrent dans cet exemple une validation individuelle. Toutes les sources
d’une même règle doivent avoir le même régime. Retenir la permission la
plus étroite si elles diffèrent.

```sql
select private.register_library_editor_rule(
  :'foyer'::uuid, :'emetteur'::uuid, :'perimetre'::jsonb,
  array['identity','traits','fact','window'], array['fact'],
  :'preuve_mandat', :'preuve_curation_et_droits', :'echeance'::timestamptz
) as regle;
```

Le serveur vérifie l’adhésion en cours et l’identité authentifiée du
déposant. Il vérifie de nouveau le contrat, les renvois, les dates, toutes
les références et la portée à chaque version. Aucun croisement entre les
sources et les noms permis. Un pointeur supplémentaire, un domaine
différent, des conditions particulières ou une restriction de réutilisation
font rester la fiche privée. Le marqueur standard `rights_not_reviewed`
demeure sur le brouillon. Seule la décision externe couvre l’usage
éditorial distinct. Aucun site tiers n’est contacté et la véracité du
contenu n’est pas établie par le serveur. Les alias et anciens noms
supplémentaires du domaine ou du lieu restent exclus de cette voie.

Le déposant sélectionne ses fichiers ensemble, sans opération technique.
Pour chaque révision admissible le serveur crée une décision liée à la
règle, au reçu et aux pointeurs contrôlés. Consulter les traces par
`private.library_document_grants.rule_id`, empreinte et foyer.
L’original, la preuve et l’identité du déposant restent privés. Les autres
membres voient les seules projections admises. Un changement de droit se
répercute sur les lectures connectées. Un appareil hors ligne doit se
reconnecter pour recevoir la nouvelle décision.

```sql
select private.revoke_library_editor_rule(:'regle'::uuid, :'motif');
```

Une seule règle active par adhésion. Un retrait, une échéance ou un départ
coupe ses effets. Pour remplacer une règle encore active, la retirer puis
enregistrer la nouvelle dans une même transaction. Aucun renouvellement
automatique. Par défaut, seuls les futurs reçus sont concernés. Si les
preuves couvrent aussi les réceptions antérieures, ajouter en dernier
argument `p_received_from => :'depuis'::timestamptz`. Le serveur rejoue
les contrôles pour les seuls reçus de cette adhésion depuis cette date.
Un refus individuel ne peut pas être contourné par le rejeu.

#### Décision individuelle sur une fiche

1. Partir de la fiche JSON effectivement vérifiée (`document`), obtenue
   dans le cadre du contrôle autorisé. Contrôler sa version et son empreinte.
   Une réponse vide dans `erreur` est attendue. Un SHA-256 du fichier brut
   calculé ailleurs peut différer de l’empreinte JSONB serveur.

   ```sql
   select private.library_document_error(:'document'::jsonb) as erreur,
          private.library_document_hash(:'document'::jsonb) as empreinte,
          :'document'::jsonb->>'dataset_version' as revision;
   ```

2. Saisir la décision documentée. `foyer` est l’UUID du seul destinataire.
   `sources_verifiees` est un objet JSON reliant chaque identifiant retenu à
   l’URL vérifiée indépendamment. `preuve` référence la décision et son
   périmètre (huit caractères au minimum). Dans cet exemple seules les
   identités et caractéristiques sont habilitées. Conserver l’UUID retourné.

   ```sql
   select private.allow_library_document(
     :'document'::jsonb, :'foyer'::uuid, array['identity','traits'],
     :'sources_verifiees'::jsonb, :'preuve'
   ) as autorisation;
   ```

   Si la fiche est déjà archivée, le serveur traite les apports immédiatement.
   Sinon, il attend le dépôt de la révision exacte. Les membres n’ont aucune
   validation à faire. Pour modifier la liste des sources d’une décision
   active de même portée, révoquer cette décision et enregistrer la nouvelle
   dans une même transaction. Une autorisation plus restreinte peut rester
   valable si une autre, plus large, est révoquée.

3. Vérifier les éléments effectivement admis et leurs sources. Les termes
   de la décision, les heures et les acteurs restent consultables dans
   `private.library_document_grants`. Une même affirmation peut être étayée
   par plusieurs décisions.

   ```sql
   select c.claim_id, c.kind, c.product_id, c.vintage, c.format_ml,
          c.payload, c.sources, c.version
   from private.library_admitted_claims(:'foyer'::uuid) c
   join private.library_claim_authorizations a using (claim_id)
   where a.grant_id = :'autorisation'::uuid;
   ```

## Réviser, révoquer ou retirer

Une correction documentaire augmente `dataset_version`. La comparaison
porte sur tout le JSONB. Un changement de contenu requiert une nouvelle
autorisation même si la version déclarée est identique. Un renommage du
fichier ou un changement d’ordre des clés JSON ne crée pas de révision.
Omettre une ancienne affirmation ne la retire pas. Deux avis incompatibles
de même autorité peuvent donc coexister, sans priorité au plus récent.

**Fin d’un droit pour un destinataire.** Révoquer seulement sa décision,
avec un motif explicite. Les autres décisions restent en vigueur.

```sql
select private.revoke_library_authorization(:'autorisation'::uuid, :'motif');
```

**Rectificatif documenté d’une affirmation.** Après avoir établi l’erreur
et contrôlé l’identifiant, les sources, la version, l’année et le volume à
l’étape 3, retirer cette seule affirmation. Le retrait est **commun à tous
les destinataires de cette même affirmation** et conservé dans
`private.library_claims`. Il ne sert pas à exprimer un choix personnel.

```sql
select private.withdraw_library_claim(:'affirmation'::uuid, :'motif');
```

Ces opérations sont idempotentes. Elles conservent la première raison, la
date et l’acteur. Refaire la lecture de l’étape 3 et contrôler les autres
formats et destinataires. Le serveur filtre les éléments retirés dès la
lecture suivante. Les appareils doivent se reconnecter pour recevoir le
nouvel état. Redéposer le fichier identique ne rétablit pas l’affirmation.

## Preuves reproductibles

- [Migration et contrôles](../supabase/migrations/20261221100000_library_deposit.sql)
  et [tests SQL du dépôt](../supabase/tests/database/library_deposit.test.sql)
  pour la réception, les refus, la provenance, la portée des destinataires,
  les conflits et retraits, ainsi que l’absence de mouvements.
- [Règles de cercle](../supabase/migrations/20261221150000_library_editor_rules.sql)
  et [contrôles](../supabase/tests/database/library_editor_rules.test.sql)
  pour les nouvelles fiches, les limites d’autorisation, la péremption,
  le rejeu et l’effet sur le conseil d’une bouteille existante.
- [Essai parallèle](../scripts/drinking_window/concurrent_deposit_acceptance.mjs)
  pour les trois contrats de fichier, l’exemple 1.2.0, les doublons en
  concurrence et la course entre autorisation et dépôt. Exécuté par la CI
  sur une base temporaire restaurée à partir du schéma local sans données.

Les autorisations fictives de ces tests n’ont aucun effet hors de la base
jetable.
