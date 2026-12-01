#!/usr/bin/env bash
# It2 · Analyses vectorielles et index — critères d'acceptation (chargé par scripts/verifier.sh)
# Les mesures viennent de : scripts/executer_sql.sh analyses/r1_r3_mesures.sql

section 'It2 · Analyses vectorielles et index'
# coalesce : bool_and ignore les NULL, un plan sans aucun index passerait sinon pour conforme
controle_vrai   'Plans : après index, R1 et R2 passent par un index GiST' \
  "SELECT count(*) = 2 AND bool_and(coalesce(index_utilises, '') LIKE '%geom%')
   FROM analyses.mesure_derniere WHERE etat = 'avec index' AND code IN ('R1', 'R2')"
# Sur une table de quelques lignes, lire toute la table coûte moins qu'un passage par l'index : l'optimiseur
# a raison de garder un Seq Scan (risque prévu par le plan) ; l'index sert dès que caserne grandit.
controle_vrai   'Plans : R3 passe par caserne_geom_gist, sauf si caserne a moins de 100 lignes (Seq Scan normal)' \
  "SELECT coalesce(index_utilises, '') LIKE '%caserne_geom_gist%' OR (SELECT count(*) FROM feuxsig.caserne) < 100
   FROM analyses.mesure_derniere WHERE etat = 'avec index' AND code = 'R3'"
afficher        'R3 : index utilisé · casernes' \
  "SELECT coalesce(m.index_utilises, 'aucun (Seq Scan)') || ' · ' || (SELECT count(*) FROM feuxsig.caserne) || ' caserne(s)'
   FROM analyses.mesure_derniere m WHERE m.etat = 'avec index' AND m.code = 'R3'"
controle_valeur 'Mesures : R1 à R3 mesurées sans et avec index' 6 \
  "SELECT count(*) FROM analyses.mesure_derniere WHERE etat IN ('sans index', 'avec index') AND code IN ('R1', 'R2', 'R3')"
afficher        'temps (ms, 2e exécution) sans → avec index' \
  "SELECT string_agg(code || ' : ' || sans || ' → ' || avec, ' · ' ORDER BY code)
   FROM (SELECT code, max(temps_ms) FILTER (WHERE etat = 'sans index') AS sans,
                      max(temps_ms) FILTER (WHERE etat = 'avec index') AS avec
         FROM analyses.mesure_derniere GROUP BY code) s"
controle_vrai   'Complétude : un douar exposé par douar, aucune distance NULL' \
  "SELECT (SELECT count(*) FROM analyses.douar_exposition) = (SELECT count(*) FROM feuxsig.douar)
      AND NOT EXISTS (SELECT 1 FROM analyses.douar_exposition
                      WHERE dist_foret_m IS NULL OR dist_caserne_m IS NULL OR dist_eau_m IS NULL OR dist_route_m IS NULL)"
controle_vrai   'Cohérence : un douar situé dans une forêt est à 0 m de la forêt' \
  "SELECT coalesce(bool_and(e.dist_foret_m = 0), true)
   FROM analyses.douar_exposition e JOIN feuxsig.douar d USING (id_douar)
   WHERE EXISTS (SELECT 1 FROM feuxsig.foret f WHERE ST_Within(d.geom, f.geom))"
controle_vrai   'Zones : une ligne par année avec feu, surface positive' \
  "SELECT count(*) = (SELECT count(DISTINCT extract(year FROM date_acq)) FROM feuxsig.feu) AND bool_and(surface_ha > 0)
   FROM analyses.zones_detectees"
afficher        'exactitude : trois douars à mesurer dans QGIS (écart attendu < 1 m)' \
  "SELECT string_agg(format('%s (id %s) : forêt %s m, caserne %s m', coalesce(nom, '?'), id_douar,
                            round(dist_foret_m::numeric, 1), round(dist_caserne_m::numeric, 1)), ' · ')
   FROM (SELECT * FROM analyses.douar_exposition ORDER BY id_douar LIMIT 3) s"
