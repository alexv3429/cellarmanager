# Import local de la bibliothèque documentaire

Cette livraison prépare des documents dans la bibliothèque commune existante.
Elle ne modifie aucune cave, ne valide aucune source et ne publie aucune
fenêtre. Le mode local reste limité à un conteneur PostgreSQL sans réseau.
Un mode distant distinct utilise les RPC avec un compte curateur ordinaire ;
aucune migration ni import distant ne sont autorisés par cette documentation.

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

## Import distant après autorisation

Prérequis : migration de cette PR appliquée après sauvegarde et répétition,
référence exacte du projet Supabase vérifiée, clé **publiable** `sb_publishable_…`,
compte CellarManager disposant du droit de curateur `drinking-window`,
mot de passe de ce compte et terminal interactif. Il s'agit du compte de
l'application, pas nécessairement du compte du tableau de bord Supabase.
Ne jamais utiliser de clé `sb_secret_`, `service_role`, ni transmettre une
clé ou un mot de passe dans le chat, une commande, un fichier ou une variable
d'environnement. La clé et le mot de passe sont saisis sans écho dans le
terminal ; si le masquage n'est pas possible, le programme s'arrête.

Le client construit exclusivement `https://<référence>.supabase.co`, vérifie
le certificat TLS, refuse les redirections et authentifie le compte avec
Supabase Auth. La connexion crée une session Auth normale, même en mode de
prévisualisation ; elle n'importe aucun document. Le compte retourné est
comparé à l'adresse saisie, puis le serveur vérifie les droits de curateur à
chaque RPC. Le rapport, contenant les chemins documentaires et
la référence cible mais jamais les contenus ou identifiants de connexion, est
créé en mode `0600` sans écraser un fichier existant.

1. Après confirmation du projet cible, exécuter depuis la racine du dépôt en
   remplaçant seulement `<REFERENCE_CIBLE>` et le dossier par les valeurs
   vérifiées. La prévisualisation transmet uniquement les empreintes et les
   chemins, pas le contenu documentaire :

   ```sh
   python3 scripts/knowledge_library/import_remote.py /chemin/vers/Profiles \
     --project-ref <REFERENCE_CIBLE> --preview \
     --report /private/tmp/knowledge-preview-01.jsonl
   ```

2. Examiner le journal privé : chaque ligne `candidate` indique son chemin,
   son empreinte et si le contenu et l'emplacement existent déjà. Les lignes
   `issues` indiquent les exclusions. La prévisualisation indique les nombres
   de contenus et d'emplacements nouveaux ; elle ne prétend pas prévalider les
   identités, sources ou faits. Noter l'empreinte `plan` affichée : ce n'est pas
   un secret.
3. Après autorisation explicite de l'import, relancer avec cette empreinte et
   un **autre** journal :

   ```sh
   python3 scripts/knowledge_library/import_remote.py /chemin/vers/Profiles \
     --project-ref <REFERENCE_CIBLE> --apply --expected-plan <EMPREINTE_DU_PLAN> \
     --report /private/tmp/knowledge-import-01.jsonl
   ```

   Le programme se reconnecte, refait la prévisualisation et refuse l'action
   si le projet, le compte, les fichiers, les exclusions ou l'état des
   documents et emplacements ciblés ont changé. Confirmer ensuite dans le
   terminal en tapant `IMPORTER <REFERENCE_CIBLE>` avec la référence réelle.
   Aucun document n'est envoyé avant cette double vérification.
4. Chaque document est importé individuellement via le RPC existant ; les faits
   compatibles sont ensuite préparés en brouillon via les RPC existants. Un
   arrêt réseau, une expiration de session ou une réponse inattendue interrompt
   le processus : des écritures précédentes peuvent déjà être enregistrées et
   la dernière peut avoir réussi sans réponse. Consulter le journal privé,
   refaire une prévisualisation et obtenir une nouvelle autorisation avant de
   reprendre. L'idempotence évite de dupliquer contenus et emplacements.
   Les vérifications d'identité, les conflits et les droits des sources ne sont
   jamais contournés. Aucune approbation ni publication n'est effectuée.

Pour ajouter ultérieurement un ZIP, le placer dans le dossier documentaire et
reprendre les étapes 1–4 avec de nouveaux noms de journaux. Les profils JSON de
producteurs pourront suivre le même circuit d'échange existant ; leur import
constitue une opération séparée de cette intervention.

### Contributions éditoriales appartenant à CellarManager

Après déploiement de la migration de partage éditorial, une sélection de
profils dont CellarManager détient les droits peut être partagée sans déclarer
leurs sources vérifiées ni exposer les documents d'origine. Ajouter
`--share-owned-editorial` **aux deux commandes**, prévisualisation et import.
Le choix est lié à l'empreinte du plan ; la confirmation devient
`IMPORTER-ET-PARTAGER <REFERENCE_CIBLE>`. Cette option atteste les droits pour
**tous les profils reconnus dans le dossier sélectionné** : ne pas l'utiliser
sur un ensemble contenant des contributions de tiers ou aux droits inconnus.
Elle partage uniquement les faits typés préparés en tant qu'estimations ou
recommandations éditoriales et les fenêtres déjà structurées qui sont liées
aux profils sélectionnés ; elle ne les transforme pas en références
approuvées. Le journal distingue les associations partagées des validations.

Pour partager les profils **déjà archivés**, sans envoyer ni réimporter les
documents, utiliser le même dossier avec `--share-existing` à la place de
`--share-owned-editorial` sur la prévisualisation puis l'exécution :

```sh
python3 scripts/knowledge_library/import_remote.py /chemin/vers/Profiles \
  --project-ref <REFERENCE_CIBLE> --preview --share-existing \
  --report /private/tmp/knowledge-sharing-preview.jsonl
python3 scripts/knowledge_library/import_remote.py /chemin/vers/Profiles \
  --project-ref <REFERENCE_CIBLE> --apply --share-existing --expected-plan <EMPREINTE_DU_PLAN> \
  --report /private/tmp/knowledge-sharing-apply.jsonl
```

La confirmation est `PARTAGER <REFERENCE_CIBLE>`. Seules les empreintes des
profils reconnus déjà archivés sont transmises ; l'empreinte du plan comprend
l'état de partage et rend obligatoire une nouvelle prévisualisation si celui-ci
change. L'option atteste les droits pour tous les profils reconnus dans la
sélection ; elle ne doit pas viser des contributions dont les droits sont
inconnus. Les sources restent non vérifiées et les documents originaux privés.

### Mesure locale de référence

Sur un instantané **historique** de la cave contenant 805 vins actifs, une
simulation de partage de 82 profils a été effectuée dans une transaction
annulée. Avant partage : 2 fenêtres personnelles, 1 référence approuvée,
753 estimations de l'ancien modèle et 49 vins sans fenêtre. Après simulation :
2 fenêtres personnelles et la référence approuvée conservées, 296 estimations
éditoriales sélectionnées, 457 estimations de l'ancien modèle et 49 vins sans
fenêtre. La simulation a préparé 568 fenêtres et 70 faits supplémentaires ;
4 395 éléments ont été mis de côté par les contrôles existants. Une structure
partagée complète était applicable à 35 vins pour le calcul des accords ; ces
35 vins disposaient aussi d'un ancien profil. Le cas sans ancien profil est
couvert par un test synthétique de bout en bout.

Cette mesure ne comprend pas les imports plus récents et ne constitue pas un
résultat de production. Elle ne prétend pas que les éléments mis de côté sont
tous des vins distincts ni que leurs sources sont vérifiées. Les fenêtres
officielles et les données personnelles n'ont pas été modifiées.

## Répétition de livraison du 13 décembre 2026

Une sauvegarde fraîche PostgreSQL à instantané unique a été chiffrée, copiée
dans le dossier Drive privé, téléchargée séparément et ouverte en lecture seule
par le propriétaire. L'empreinte de l'image récupérée et celle du dump
déchiffré correspondent aux originaux. La copie a été restaurée dans un
conteneur PostgreSQL sans réseau ; la migration proposée s'y applique. Les
empreintes des trois versions, 283 fenêtres, 698 preuves, 413 avis, deux dates
privées, vins et positions restent identiques. Les résultats du moteur pour
807 vins et les empreintes calculées des 413 avis sont identiques avant/après ;
les permissions ciblées des lecteurs existants sont inchangées. La restauration
utilise `--no-owner` dans cette copie : elle ne démontre pas à elle seule une
reconstruction intégrale des propriétaires et de l'infrastructure. L'accès au
schéma `extensions` a été accordé uniquement dans la copie pour exécuter pgTAP ;
ce n'est pas une modification de production. Une sauvegarde fraîche et un
nouveau préflight seront nécessaires immédiatement avant toute intervention
autorisée.

La migration répétée est `20261213120000_knowledge_library_document_intake.sql`,
empreinte SHA-256 `3a989eefcb278bd89fb073de9d994d8e55df57c4d0704c7bafeaea67900dd98b`.
Le contrôle SQL ciblé comporte 21 assertions ; les tests du client comprennent
un parcours avec RPC réels sur une base isolée et des tests de transport
simulé. La connexion Auth et le transport HTTP ne sont pas exercés contre la
production avant autorisation. La migration et cette empreinte doivent être
recontrôlées avant toute intervention.

Retour arrière : arrêter l'import en cas d'anomalie et conserver son journal ;
ne pas supprimer les tables ou les documents importés. Privilégier un correctif
ciblé après diagnostic et autorisation. La restauration intégrale ou la
révocation des nouveaux accès nécessite une décision explicite, en tenant
compte des écritures intervenues depuis la sauvegarde.

## Suite, hors de cette livraison

- Étendre progressivement les adaptateurs aux autres familles réellement
  rencontrées et aux champs de cuvées non encore préparés.
- Ajouter une administration et une recherche ergonomiques pour les documents.
- Affiner le rapprochement des sources, leurs droits et leur indépendance ; ne
  pas déduire une approbation de l'import ou de la présence de plusieurs liens.

## Actualisation des profils déjà autorisés

Le traitement serveur réutilise uniquement les profils dont l'autorisation de
partage et l'empreinte correspondent toujours au document archivé. Il utilise le
planificateur PostgreSQL existant, par petits lots ; aucune réimportation ni
nouvelle validation éditoriale n'est effectuée. L'exécution automatique est
tracée séparément de l'autorisation initiale, sans exposer les documents ou
accorder de nouveaux droits aux utilisateurs.

Une empreinte des fonctions de préparation et de rapprochement déclenche une
nouvelle actualisation lorsque ces mécanismes changent. Les tentatives sont
idempotentes ; les échecs sont conservés sans contenu privé et limités à trois
essais par version du mécanisme. Les cas non traitables restent visibles pour
diagnostic plutôt que d'être silencieusement validés ou publiés.
