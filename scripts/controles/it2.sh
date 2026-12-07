#!/usr/bin/env bash
# It2 · Analyses vectorielles et index — critères d'acceptation (chargé par scripts/verifier.sh)
# Les mesures viennent de : scripts/executer_sql.sh analyses/mesures_index.sql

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
# R4 : la même recherche KNN que R3 sur une table assez grande (douar) pour que l'index serve vraiment
controle_vrai   'Plans : après index, R4 (douar le plus proche, KNN <->) passe par douar_geom_gist' \
  "SELECT coalesce(index_utilises, '') LIKE '%douar_geom_gist%'
   FROM analyses.mesure_derniere WHERE etat = 'avec index' AND code = 'R4'"
controle_valeur 'Mesures : R1 à R4 mesurées sans et avec index, temps de planification compris' 8 \
  "SELECT count(*) FROM analyses.mesure_derniere
   WHERE etat IN ('sans index', 'avec index') AND code IN ('R1', 'R2', 'R3', 'R4') AND planification_ms IS NOT NULL"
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
# Une route qui traverse une zone (ST_Crosses) y a forcément une longueur : chaque route coupée doit se retrouver
# dans routes_dans_zones (ST_Length de ST_Intersection), et aucune part du réseau ne peut dépasser 100 %.
controle_vrai   'Routes dans les zones : chaque route coupée y a une longueur, part du réseau entre 0 et 100 %' \
  "SELECT coalesce(bool_and(part_reseau_pct BETWEEN 0 AND 100), true)
      AND NOT EXISTS (SELECT 1 FROM analyses.routes_coupees c
                      WHERE NOT EXISTS (SELECT 1 FROM analyses.routes_dans_zones z
                                        WHERE z.annee = c.annee AND z.type_route IS NOT DISTINCT FROM c.type_route))
   FROM analyses.routes_dans_zones"
afficher        'routes dans les zones détectées : année la plus touchée' \
  "SELECT annee || ' : ' || sum(longueur_km) || ' km sur ' || sum(routes) || ' routes'
   FROM analyses.routes_dans_zones GROUP BY annee ORDER BY sum(longueur_km) DESC LIMIT 1"
# Choix du type geometry en 32629 plutôt que geography (docs/mesures.md) : écart sur les distances douar → caserne
afficher        'geometry 32629 contre geography : écart des distances douar → caserne (moyen, maximal)' \
  "SELECT round(100 * avg(e), 3) || ' %, ' || round(100 * max(e), 3) || ' %'
   FROM (SELECT abs(ST_Distance(d.geom, c.geom)
                    / nullif(ST_Distance(ST_Transform(d.geom, 4326)::geography, ST_Transform(c.geom, 4326)::geography), 0)
                    - 1)::numeric AS e
         FROM analyses.douar_exposition x JOIN feuxsig.douar d USING (id_douar) JOIN feuxsig.caserne c USING (id_caserne)) s"
afficher        'exactitude : trois douars à mesurer dans QGIS (écart attendu < 1 m)' \
  "SELECT string_agg(format('%s (id %s) : forêt %s m, caserne %s m', coalesce(nom, '?'), id_douar,
                            round(dist_foret_m::numeric, 1), round(dist_caserne_m::numeric, 1)), ' · ')
   FROM (SELECT * FROM analyses.douar_exposition ORDER BY id_douar LIMIT 3) s"
