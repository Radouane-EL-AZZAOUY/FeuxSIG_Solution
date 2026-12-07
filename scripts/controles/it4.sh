#!/usr/bin/env bash
# It4 · Big Data avec Sedona — critères d'acceptation (chargé par scripts/verifier.sh)
# Préalable : scripts/executer_sedona.sh (Sedona, écriture JDBC, cohérence, comparaison PostGIS).

section 'It4 · Big Data avec Sedona'
afficher        'volume traité par Sedona (objectif : au moins 5 millions de détections)' \
  "SELECT max(detections) || ' détections, ' || max(partitions) || ' partitions' FROM analyses.sedona_strategies"
controle_vrai   'Stratégies : diffusion, KDB-Tree et Quad-Tree donnent le même total' \
  "SELECT count(*) = 3 AND count(DISTINCT total) = 1 FROM analyses.sedona_strategies"
afficher        'temps (s) par stratégie' \
  "SELECT string_agg(strategie || ' ' || secondes || ' s (' || operateur || ')', ' · ') FROM analyses.sedona_strategies"
controle_vrai   'Plan : opérateur de jointure spatiale, jamais BroadcastNestedLoopJoin' \
  "SELECT bool_and(operateur IN ('BroadcastIndexJoin', 'RangeJoin')) FROM analyses.sedona_strategies"
controle_vrai   'Reprojection : même point dans Sedona et PostGIS (écart < 1 cm)' \
  "SELECT reprojection_m < 0.01 FROM analyses.coherence_sedona ORDER BY id DESC LIMIT 1"
controle_valeur 'Cohérence : récurrence Sedona identique à celle de It3' 0 \
  "SELECT differences FROM analyses.coherence_sedona ORDER BY id DESC LIMIT 1"
controle_vrai   'Couche H reconstruite depuis Sedona : même répartition qu It3' \
  "SELECT h_identique FROM analyses.coherence_sedona ORDER BY id DESC LIMIT 1"
controle_vrai   'Comparaison : jointure mesurée dans PostGIS seul' \
  "SELECT count(*) > 0 FROM analyses.mesure_derniere WHERE code = 'S1'"
# « PostGIS indexé » doit vraiment passer par l'index des points : un index créé dans la même transaction qu'un UPDATE
# de sa colonne est ignoré (indcheckxmin), et la jointure retombe sur un plan trois fois plus lent.
controle_vrai   'Comparaison : S1 passe par l index GiST des détections (firms_med_geom_gist)' \
  "SELECT coalesce(index_utilises, '') LIKE '%firms_med_geom_gist%' FROM analyses.mesure_derniere WHERE code = 'S1'"
afficher        'PostGIS indexé (ms) / meilleure stratégie Sedona (s)' \
  "SELECT (SELECT temps_ms FROM analyses.mesure_derniere WHERE code = 'S1' LIMIT 1) || ' ms / '
          || (SELECT min(secondes) FROM analyses.sedona_strategies) || ' s'"
