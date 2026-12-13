# Inventaire des justifications de fenêtres en préparation

Relevé en lecture seule sur le projet officiel le 8 décembre 2026. Aucune
justification, source, décision ni fenêtre n'a été modifiée. Périmètre : lignes
des versions `draft`, à l'exclusion de la ligne du pilote déjà publiée
(`e270a721-3405-12d1-2703-d2d86cf0602d`).

| Résultat | Nombre |
| --- | ---: |
| Fenêtres examinées | 280 |
| Justifications absentes ou vides | 0 |
| Formulations susceptibles d'évoquer une étape temporaire | 52 |
| Dont « toujours candidats » | 51 |
| Dont « non validée » | 1 |

Il s'agit d'une recherche textuelle, pas d'une vérification éditoriale de
chaque phrase. Les 51 premières contiennent aussi des réserves sur les sources
qui ne doivent pas être supprimées mécaniquement. La ligne comportant « non
validée » est `7bf13d32-56af-49d6-a12d-eeb52c51ece3`. Aucun résultat ne
prouve à lui seul qu'une justification sans mot-clé est prête à être publiée.

La requête suivante donne l'inventaire détaillé et reproductible des lignes
repérées. Elle est strictement en lecture seule et ne corrige rien :

```sql
BEGIN READ ONLY;
SELECT r.id, r.version_id, r.scope, r.vintage_year, r.rationale
FROM public.drinking_window_reference_rows AS r
JOIN public.drinking_window_reference_versions AS v ON v.id = r.version_id
WHERE v.status = 'draft'
  AND r.id <> 'e270a721-3405-12d1-2703-d2d86cf0602d'
  AND r.rationale ~* '(candidat|non validée|non validé|à valider|à vérifier|avant.{0,50}(publi|valid|approb)|before.{0,50}(publi|approv)|requires? .{0,80}(review|approv)|pending.{0,40}(review|approv)|not (reviewed|approved))'
ORDER BY r.id;
COMMIT;
```

## Point de compatibilité pour l'implémentation

La fonction de hachage des sujets de révision sérialise actuellement toute la
ligne de `drinking_window_reference_rows` avec `to_jsonb(r)`. Ajouter simplement
une colonne à cette table changerait donc également le hachage des anciennes
lignes, même si sa valeur était nulle. Cela pourrait invalider des approbations
et des empreintes déjà enregistrées, notamment celles de la version 3. Toute
évolution du modèle doit conserver les anciens hachages à l'identique et être
répétée avec des données synthétiques avant toute proposition de déploiement.

## Correction proposée pour le pilote — non publiée

Conserver la version 3 et ses preuves inchangées. Préparer une nouvelle
révision sélective de la même identité, avec les mêmes trois années et les mêmes
liens de preuve, puis la soumettre au contrôle et à la publication habituels.
Le statut de cette nouvelle révision doit provenir des décisions et de la
publication, pas du texte de justification.

Français : « Estimation CellarManager. À tester dès 2025 ; période optimale
probable de 2028 à 2040. Les indications de garde disponibles pour cette cuvée
divergent. La fin de l’optimum en 2040 est une estimation éditoriale retenue
après examen ; elle n’est pas présentée comme une date publiée par le domaine. »

English: “CellarManager estimate. Start tasting in 2025; the probable optimal
period is 2028–2040. Available drinking horizons for this wine differ. The
2040 end of the optimum is an editorial estimate selected after review; it is
not presented as a date published by the producer.”

Ces textes constituent une proposition locale : aucun ne constitue à lui seul
une traduction validée ou une publication. Le stockage des traductions et leur
liaison aux empreintes, contrôles et restaurations restent à implémenter et à
tester. Les liens de preuve ne démontrent pas à eux seuls l'indépendance des
sources ; celle-ci ne doit pas être déduite du nombre de liens ni d'URL.

## Travaux restant nécessaires avant livraison

- Associer les traductions validées à la révision précise de la fenêtre, sans
  créer de catalogue d'identités supplémentaire. Une modification doit rendre
  périmée l'approbation correspondante ; une publication ou une restauration
  doit retrouver exactement les textes de la version sélectionnée.
- Conserver strictement le calcul historique des empreintes pour les lignes
  existantes, y compris les versions publiées et les anciennes approbations.
- Exposer séparément le statut vérifié, les liens de preuve et les sources
  distinctes. L'indépendance de ces dernières nécessite une information
  vérifiable : des identifiants de source différents ne la prouvent pas.
- Préparer et tester une révision éditoriale du pilote, avec prévisualisation
  et contrôle des preuves, sans la publier dans le cadre de ce travail.
- Répéter les scénarios complets de publication et de restauration sur un banc
  vierge, puis valider les langues et les éventuelles traductions manquantes.

Les avertissements d'interface de cette branche sont des garde-fous
provisoires, pas une correction complète ni une autorisation de déploiement.
