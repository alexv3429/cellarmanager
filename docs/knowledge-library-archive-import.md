# Import local de la bibliothèque documentaire

Cette première livraison prépare des documents dans la bibliothèque commune
existante. Elle ne modifie aucune cave, ne valide aucune source et ne publie
aucune fenêtre. L'exécution automatisée est volontairement limitée à un
conteneur PostgreSQL local sans réseau ; le déploiement et un import sur une
base distante nécessiteront une procédure et une autorisation distinctes.

## Fonctionnement

`scripts/knowledge_library/import_archives.py` parcourt un dossier sans suivre
les liens symboliques. Il lit récursivement les ZIP en mémoire, sans les
extraire ni exécuter les scripts qu'ils contiennent. Les JSON, Markdown, CSV
et textes UTF-8 sont archivés et indexés pour recherche privée ; les autres
formats, fichiers illisibles et limites de sécurité sont indiqués dans le
rapport. Les chemins relatifs comportent les noms des ZIP imbriqués. Les
empreintes SHA-256 portent sur les octets UTF-8 originaux, BOM compris.

Les profils JSON `cellarmanager.place_profile` et
`cellarmanager.producer_research` sont transmis au mécanisme existant
`import_drinking_window_profile_exchange` ; les autres JSON sont conservés
comme documents, pas convertis arbitrairement en profils. Les originaux ne
sont pas modifiés. Les contenus identiques ne sont conservés qu'une fois ;
leurs différents emplacements restent traçables. Un contenu modifié au même
emplacement constitue une nouvelle version documentaire. Les versions
structurées restent celles inscrites dans chaque profil.

Pour les régions et appellations, les faits compatibles sont préparés à l'aide
des contrôles et tables typées existants. Pour les producteurs, le style
général utilise le circuit existant. Les identités absentes ou ambiguës, les
conflits et les types non pris en charge restent dans le rapport, sans
correspondance forcée. Les faits préparés restent des brouillons ; la présence
de sources dans un document ne les rend ni vérifiées ni réutilisables.

Les fiches de synthèse sont des documents de provenance, **pas** des sources
indépendantes supplémentaires. L'import ne crée aucune preuve ni approbation.
Le nombre d'URL ne démontre pas non plus leur indépendance. Les documents et
rapports peuvent contenir des recherches privées ou des textes dont les droits
ne sont pas vérifiés : ils ne doivent pas être rendus publics automatiquement.

## Utilisation locale

Prérequis : Python 3, Docker, un conteneur PostgreSQL CellarManager en mode
`--network none`, un schéma contenant toutes les migrations jusqu'à celle de
ce chantier, et un compte curateur de test dans cette base. Utiliser une base
jetable distincte de toute cave ; ne pas monter de secrets de production. Le
conteneur doit fournir `psql` et le rôle local `supabase_admin` ; la commande
prend ensuite le rôle `authenticated` et applique les permissions curateur.

Depuis la racine du dépôt, effectuer d'abord un inventaire :

```sh
python3 scripts/knowledge_library/import_archives.py /chemin/vers/Profiles \
  --report /private/tmp/knowledge-scan.json
```

Puis, uniquement sur le banc isolé :

```sh
python3 scripts/knowledge_library/import_archives.py /chemin/vers/Profiles \
  --apply-local --container NOM_DU_CONTENEUR --database NOM_DE_LA_BASE \
  --curator UUID_DU_CURATEUR_DE_TEST --report /private/tmp/knowledge-import-1.json
```

Répéter la commande avec un **nouveau nom de rapport** après l'ajout de
documents. Le rapport, créé avec le mode `0600` et jamais écrasé, détaille
chaque chemin, ses avertissements et les résultats des prévisualisations de
faits. Si les documents sont déjà présents, `new_documents` vaut zéro.
La phase documentaire et la préparation des faits sont deux transactions :
si la seconde échoue, le message le précise et une relance réutilise les
documents déjà enregistrés. La recherche SQL curateur
`public.search_knowledge_library_documents('Morgon', 25)` retourne les
emplacements et empreintes ; elle ne permet pas l'accès aux utilisateurs sans
autorisation de révision.

Sur le banc de validation de cette livraison, les commandes réellement utilisées
pour l'import initial et sa répétition sont les suivantes. Elles ne conviennent
qu'à ce conteneur local isolé et à son curateur fictif ; le dossier `/private/tmp`
est temporaire et n'est pas une sauvegarde pérenne.

```sh
python3 scripts/knowledge_library/import_archives.py /private/tmp/Profiles \
  --apply-local --container cm-knowledge-library-local --database knowledge_final \
  --curator fa999999-0000-4000-8000-000000000001 \
  --report /private/tmp/knowledge-library-verified-first-20261213.json

python3 scripts/knowledge_library/import_archives.py /private/tmp/Profiles \
  --apply-local --container cm-knowledge-library-local --database knowledge_final \
  --curator fa999999-0000-4000-8000-000000000001 \
  --report /private/tmp/knowledge-library-verified-second-20261213.json
```

Pour un import incrémental, ajouter les nouveaux fichiers au dossier source,
puis relancer cette même commande avec un autre chemin `--report`. Il n'est
pas nécessaire de supprimer les anciennes archives : leurs contenus et leurs
emplacements déjà enregistrés sont réutilisés.

## Démonstration et limites

Le test `scripts/knowledge_library/demo_morgon.sql` utilise le profil réel
Morgon et la résolution existante d'une appellation rouge 2022. Il simule une
révision dans une transaction intégralement annulée : 2024 / 2026–2035.
Cette simulation ne constitue ni une vérification des sources ni une
publication ; elle ne remplace pas les étapes de validation effectives.
Sur le banc de validation :

```sh
docker exec -i cm-knowledge-library-local psql -U supabase_admin \
  -d knowledge_final -X -v ON_ERROR_STOP=1 < scripts/knowledge_library/demo_morgon.sql
```

Les dates proviennent du groupe `morgon-generique`, millésime 2022, du fichier
`Beaujolais/Morgon/morgon-appellation-profile.json` et de sa copie dans
`cellarmanager-morgon-1.0.0.zip`. Sa justification décrit un vin intense et
équilibré. Les références indiquées sont les identifiants `inter`, `cdc`,
`wsg` et `rvf2026` du profil. Ce sont des pistes à examiner : leurs droits,
leur indépendance et leur soutien précis aux trois dates ne sont pas validés
par cet import.

La première lecture de la copie fournie contenait des documents en double,
des archives dans des archives et des JSON de plusieurs familles. Tous les
formats ne sont pas structurés automatiquement : le rapport est la référence
pour les éléments archivés mais non interprétés, les identités manquantes et
les conflits. La production n'est pas modifiée par ce chantier.

### Bilan local du 13 décembre 2026

- 2 103 occurrences documentaires lues ; 1 322 contenus distincts archivés
  (501 CSV, 343 JSON, 430 Markdown et 48 textes) et 781 réutilisations.
- 161 profils d'échange distincts reconnus : 144 appellations, 11 régions et
  6 producteurs. Un profil archivé n'est pas un profil publié.
- 156 liens d'import vers 152 faits structurés distincts en préparation. Ils ne
  sont pas automatiquement vérifiés ou utilisables comme conseils officiels.
- Sur 1 598 contrôles de préparation de faits : 1 113 signalent une identité
  manquante, 124 un conflit et 205 un champ non pris en charge ; les 156 autres
  sont déjà préparés sur le banc. Les 301 JSON d'une autre famille sont
  conservés comme documents mais non interprétés comme profils d'échange.
- Les 68 fichiers non pris en charge sont 25 manifestes SHA-256, 15 scripts
  Python, 14 scripts SQL et 14 scripts TypeScript. Ils n'ont pas été exécutés
  ni importés ; les manifestes ne sont donc pas vérifiés par cet outil. Leurs
  chemins complets figurent dans le tableau `issues` du rapport local.

## Suite, hors de cette livraison

- Étendre progressivement les adaptateurs aux autres familles réellement
  rencontrées et aux champs de cuvées non encore préparés.
- Ajouter une administration et une recherche ergonomiques pour les documents,
  ainsi qu'un parcours sécurisé d'import sur la base commune après validation.
- Affiner le rapprochement des sources, leurs droits et leur indépendance ; ne
  pas déduire une approbation de l'import ou de la présence de plusieurs liens.
