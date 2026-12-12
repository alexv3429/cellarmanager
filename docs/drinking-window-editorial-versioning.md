# Révisions éditoriales et traductions des fenêtres

## Séparation des responsabilités

L'applicabilité canonique reste calculée par la clé d'identité existante :
producteur, cuvée, millésime, format, appellation, région, couleur et groupe
de garde. Les dates, le texte original et ses preuves appartiennent à une
ligne de révision. La langue de l'original et les traductions sont reliées à
cette ligne dans des tables relationnelles privées ; elles ne constituent ni
un second catalogue ni des données de cave.

Les décisions de révision et les publications restent enregistrées par les
mécanismes existants. Une modification éditoriale ne modifie pas l'identité ni
les dates. Les changements linguistiques d'un brouillon sont journalisés et
seule une personne habilitée peut les effectuer. La copie d'une fenêtre active
vers un brouillon n'approuve ni ne publie la correction.

## Contrats de hachage

La migration conserve les implémentations historiques sous les noms
`drinking_window_review_subject_hash_v1` et `drinking_window_semantic_hash_v1`.
Pour une ligne sans métadonnées linguistiques, les fonctions habituelles
renvoient exactement le hachage v1 : aucune ligne historique, empreinte
enregistrée ou approbation n'est réécrite.

Pour une ligne dotée de métadonnées, le contrat `review-v2` hache le résultat
v1 et un objet `editorial-v2` contenant la langue, l'empreinte du texte source
et les traductions ordonnées, avec leur empreinte source. Le contrat
`semantic-v2` procède de même pour les comparaisons entre versions. Ainsi une
modification du texte ou d'une traduction modifie l'empreinte à approuver,
sans changer l'identité canonique.

Chaque traduction est liée à l'empreinte du texte original auquel elle se
rapporte. Si celui-ci change, la traduction est marquée périmée ; la
prépublication sélective bloque jusqu'à sa correction ou son retrait. Une
traduction absente est explicitement signalée. La langue ne doit jamais être
devinée pour les anciennes données qui n'en déclarent pas.

La publication sélective matérialise les traductions avec la ligne choisie et
conserve leur contenu dans l'instantané d'audit. La restauration réutilise la
ligne historique et ses traductions immuables. L'ancien publieur global refuse
les nouvelles lignes dotées de métadonnées linguistiques, car il ne sait pas
les matérialiser ; le flux sélectif est requis pour celles-ci.
Le mécanisme historique de copie d'un brouillon non sélectif recopie également
les langues et traductions avec chaque ligne, sans recopier une approbation.

Les liens de preuve sont distincts des sources enregistrées. Même plusieurs
enregistrements de source ou plusieurs URL ne suffisent pas à établir leur
indépendance. L'interface doit présenter celle-ci comme non établie en
l'absence de preuve explicite.

## Périmètre et limites de la proposition

La préparation d'une correction depuis une fenêtre publiée copie aussi, le
cas échéant, son groupe de garde, ses membres et leurs liens de preuve vers le
brouillon. Les termes temporaires repérés automatiquement sont des alertes conservatrices,
pas une preuve que les autres textes sont exempts de telles formulations.
Les 52 lignes de l'inventaire doivent être examinées individuellement avant
leur publication ; aucune correction collective ne doit être appliquée.

Le 12 décembre 2026, une lecture seule de l'instantané officiel a montré que
l'empreinte d'approbation enregistrée correspond exactement au recalcul v1 de
son texte et de ses preuves. L'empreinte du membre de la version 3 correspond
également à son recalcul actuel. Les éléments communs de cet instantané ont
été reconstruits à partir des données locales et des identifiants et dates de
l'instantané publié, puis le même calcul a été exécuté sur deux bancs locaux :
avant et après la migration. Les deux donnent l'empreinte approuvée
`0e32e46d58be74065d85593229728baa7fec9972b7ee4c3df8a5352ca437b7bd`.
Ce contrôle porte sur l'instantané d'approbation ; il ne remplace pas une
répétition de déploiement sur une sauvegarde complète. La version officielle
n'a pas été modifiée.

## Candidat local du pilote

Une copie du brouillon initial a été préparée sur le banc temporaire seulement.
Elle concerne Côte du Py 2022 rouge en 750 ml, conserve 2025 / 2028–2040 et les
deux liens de preuve vers une source enregistrée, et contient les textes
français et anglais proposés dans l'inventaire associé. Elle comporte zéro
décision de revue et n'est pas publiée. Son numéro local ne correspond pas au
numéro de la version officielle. Les données de production et les 280 autres
fenêtres n'ont pas été modifiées.

Attention : le jeu reconstruit par les migrations porte encore l'ancien
identifiant canonique local du producteur, alors que la production utilise
l'identifiant issu d'une harmonisation ultérieure. Le millésime, la cuvée,
l'appellation, la région et le format correspondent, mais le brouillon local
n'est pas une révision sélective directement fondée sur la version 3
officielle. Avant toute intervention, il faudra préparer la correction à
partir de la fenêtre publiée actuelle et vérifier à nouveau ses identifiants,
ses preuves et son impact. Aucun rapprochement de cave n'est nécessaire.

## Validation locale du 12 décembre 2026

- Reconstruction sur un projet Supabase local séparé, avec les migrations
  historiques puis `20261212120000_drinking_window_editorial_translations.sql`.
  Aucune migration distante n'a été exécutée.
- Suite SQL complète sur le banc vierge : 128 fichiers et 5 147 assertions
  réussies. Les tests sont transactionnels et les publications de ce parcours
  sont synthétiques. Une exécution avec le candidat local déjà présent a
  échoué sur neuf assertions dans cinq fichiers ; plusieurs fixtures supposent
  notamment que la prochaine version est la version 3. La base a été reconstruite
  pour respecter leurs préconditions, sans supprimer ni modifier les assertions ;
  le candidat a été recréé après la suite. Cette dépendance est à corriger
  séparément si l'on souhaite exécuter la suite sur une base non vierge.
- Couverture ciblée : conservation du contrat v1, permissions de révision,
  traduction liée au texte source, refus après changement non approuvé,
  correction à dates et identité constantes, prévisualisation des textes,
  matérialisation, immutabilité et restauration des traductions, conservation
  des fenêtres voisines et copie des groupes régionaux.
- Le test de concurrence existant du dépôt a été lancé sur un clone local de
  schéma sans données utilisateur : réessai idempotent et publications
  concurrentes correctement sérialisés. Il ne constitue pas un test de
  concurrence spécifique à une édition de traduction.
- `git diff --check` et `npm run web:ci` : réussis ; 167 fichiers, 1 035 tests
  web réussis et un ignoré, puis build réussi. Les avertissements de lint et
  de taille de bundle restent présents. Ces tests automatisés ne remplacent
  pas une revue fonctionnelle interactive de l'administration.

## Vérification ciblée du 13 décembre 2026

La chaîne complète des migrations a été rejouée sur un nouveau projet Supabase
local. Les 128 fichiers SQL ont réussi, avec 5 149 assertions, notamment les
deux nouvelles vérifications de copie des traductions. Le test de concurrence
sur sessions distinctes a confirmé qu'une des deux modifications concurrentes
d'une traduction est refusée comme périmée ; les tests préexistants de
publications concurrentes et de réessai idempotent ont également réussi.
Il ne s'agit pas d'une preuve exhaustive de tous les entrelacements possibles.

Sur l'aperçu fictif isolé, la fiche distingue la référence publiée et le
brouillon ; la correction annonce préserver identité, dates et sources sans
publication ; le formulaire distingue original et traduction ; et la sélection
à publier présente son périmètre. L'aperçu désactive les écritures et ne
remplace pas un test de bout en bout avec authentification réelle ; les cycles
de publication et de restauration ont été exercés par les tests SQL locaux.
La correction éditoriale du pilote officiel est reportée à un chantier séparé.
