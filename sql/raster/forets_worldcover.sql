-- F4 · (option T3.10) Forêts OSM comparées aux arbres et arbustes de WorldCover à 10 m · It3 · B
-- Entrée : analyses.occupation_10m (scripts/importer_raster.sh), tuiles 100 × 100.
-- Écart attendu : OSM sous-cartographie souvent le maquis ; WorldCover voit aussi les vergers et les haies.
SELECT 'WorldCover ' || CASE (dp).val WHEN 10 THEN 'arbres (10)' ELSE 'arbustes (20)' END AS source,
       round(sum(ST_Area((dp).geom)) / 10000) AS surface_ha
FROM (SELECT ST_DumpAsPolygons(rast) AS dp FROM analyses.occupation_10m) s
WHERE (dp).val IN (10, 20)
GROUP BY (dp).val
UNION ALL
SELECT 'OSM ' || type_vegetation, round(sum(ST_Area(geom)) / 10000)
FROM feuxsig.foret GROUP BY type_vegetation
ORDER BY 1;
