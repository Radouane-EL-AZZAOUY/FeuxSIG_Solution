#!/usr/bin/env bash
# It3 · Raster et carte de risque — critères d'acceptation (chargé par scripts/verifier.sh)

section 'It3 · Raster et carte de risque'
controle_vrai 'Alignement : P, V et H sur la même grille' \
  "SELECT ST_SameAlignment(p.rast, v.rast) AND ST_SameAlignment(p.rast, h.rast)
   FROM analyses.pente_cl p, analyses.vegetation_cl v, analyses.historique h"
controle_vrai 'Valeurs : la carte ne contient que les classes 1 à 4' \
  "SELECT bool_and((vc).value BETWEEN 1 AND 4) FROM (SELECT ST_ValueCount(rast, 1) AS vc FROM analyses.risque) s"
afficher      'pixels par classe' \
  "SELECT string_agg((vc).value || ' : ' || (vc).count, ' · ' ORDER BY (vc).value)
   FROM (SELECT ST_ValueCount(rast, 1) AS vc FROM analyses.risque) s"

# Recalcul indépendant (formule réécrite ici, sans appeler analyses.classe_risque) sur 3 pixels pris au hasard
controle_vrai 'Calcul : 3 pixels recalculés à la main depuis P, V et H' \
  "WITH px AS (SELECT (pc).geom AS g FROM (SELECT ST_PixelAsCentroids(rast, 1) AS pc FROM analyses.risque) s
               ORDER BY md5((pc).x || ',' || (pc).y) LIMIT 3),
        v AS (SELECT ST_Value(r.rast, g) AS r, ST_Value(p.rast, g) AS p, ST_Value(ve.rast, g) AS v,
                     coalesce(ST_Value(h.rast, g), 0) AS n
              FROM px, analyses.risque r, analyses.pente_cl p, analyses.vegetation_cl ve, analyses.historique h)
   SELECT count(*) = 3 AND bool_and(r = round(0.3 * p + 0.4 * v + 0.3 *
            CASE WHEN n = 0 THEN 1 WHEN n = 1 THEN 2 WHEN n <= 3 THEN 3 ELSE 4 END)) FROM v"
controle_vrai 'Douars : au plus 5 % sans classe (douars sur l eau ou en bord de zone)' \
  "SELECT count(*) FILTER (WHERE classe_risque IS NULL) <= 0.05 * count(*) FROM analyses.douar_exposition"
afficher      'douars sans classe de risque' \
  "SELECT count(*) FILTER (WHERE classe_risque IS NULL) || ' sur ' || count(*) FROM analyses.douar_exposition"
afficher      'population : somme à 500 m des douars / total WorldPop de la zone' \
  "SELECT (SELECT sum(population_500m) FROM analyses.douar_exposition) || ' / '
          || round((SELECT (ST_SummaryStats(rast)).sum FROM analyses.population))"
controle_valeur 'Validation : chiffres de 2022 enregistrés' 1 \
  "SELECT count(*) FROM analyses.validation WHERE annee_test = 2022 AND gain IS NOT NULL"
afficher      'validation 2022 : part des feux en classe 3-4 / part de surface en 3-4 = gain' \
  "SELECT feux_test || ' feux : ' || part_feux_classe_3_4 || ' / ' || part_surface_3_4 || ' = ' || gain
   FROM analyses.validation WHERE annee_test = 2022"
