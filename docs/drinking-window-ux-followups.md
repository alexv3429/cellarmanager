# Bibliothèque commune — suivi après validation Mac

Le propriétaire a accepté l'ergonomie sur Mac le 6 décembre 2026. Ces points
ne bloquent pas la préparation de la Gate 5 et ne justifient pas de prolonger
le développement avant le retour d'utilisation réelle.

- Affiner, selon l'usage, la lisibilité et la concision des fiches, états,
  compteurs et messages de l'administration.
- Améliorer progressivement le traitement des exceptions d'identité propres
  à certains millésimes : elles restent à examiner dans le profil et ne
  doivent pas être acceptées automatiquement.
- Améliorer la présentation des données non prises en charge à l'import ;
  elles restent dans la contribution d'origine, sans conversion silencieuse.
- Revoir si nécessaire le parcours de sources et ses justificatifs à partir
  des usages, sans supprimer les vérifications, droits ou traces d'audit.
- Le propriétaire n'a pas directement exercé la création **groupée de
  connaissances nouvelles** lors de sa seconde validation Mac. Les tests
  automatisés couvrent la sélection des éléments compatibles, mais ce point
  reste à observer lors d'une utilisation ultérieure.
- Suivre l'erreur intermittente « JWT issued at future » : elle n'a pas été
  reproduite, sa cause n'est pas établie, et aucun contournement diminuant la
  sécurité de l'authentification n'a été ajouté.

## Suivi opérationnel après la Gate 5

- Définir une fréquence de sauvegardes chiffrées hors site, leur conservation,
  leur contrôle de restauration, les responsables et la gestion des clés.
- Répéter une reprise complète dans une infrastructure de remplacement :
  PostgreSQL, rôles, Auth, Storage, PowerSync, Cloudflare et réconciliation des
  écritures hors ligne. Mesurer les délais et documenter les exclusions.
  Ces travaux ne remplacent pas la sauvegarde fraîche et la répétition exigées
  avant la prochaine intervention.

La validation sur iPhone physique reste à réaliser après déploiement officiel
contrôlé ; elle n'est pas remplacée par une simulation de largeur d'écran.
