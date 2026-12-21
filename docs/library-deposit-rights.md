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

La décision porte sur **une révision exacte, un foyer, des catégories et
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
- [Essai parallèle](../scripts/drinking_window/concurrent_deposit_acceptance.mjs)
  pour les trois contrats de fichier, l’exemple 1.2.0, les doublons en
  concurrence et la course entre autorisation et dépôt. Exécuté par la CI
  sur une base temporaire restaurée à partir du schéma local sans données.

Les autorisations fictives de ces tests n’ont aucun effet hors de la base
jetable.
