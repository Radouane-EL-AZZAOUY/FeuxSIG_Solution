-- Optimisation, couche 3 · structure : tailles des tables, forêts simplifiées pour l'affichage · It6 · B

-- Taille de chaque table (index compris) ; une table partitionnée compte ses partitions
CREATE OR REPLACE VIEW analyses.taille_tables AS
SELECT n.nspname || '.' || c.relname AS table_nom,
       CASE c.relkind WHEN 'p' THEN (SELECT sum(pg_total_relation_size(relid)) FROM pg_partition_tree(c.oid))
                      ELSE pg_total_relation_size(c.oid) END AS octets
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN ('feuxsig', 'analyses') AND c.relkind IN ('r', 'p') AND NOT c.relispartition;

-- Forêts simplifiées à 20 m pour l'affichage (les analyses gardent la géométrie complète)
DROP TABLE IF EXISTS analyses.foret_affichage CASCADE;   -- la vue simplification_forets est recréée plus bas
CREATE TABLE analyses.foret_affichage AS
SELECT id_foret, nom, type_vegetation,
       ST_Multi(ST_SimplifyPreserveTopology(geom, 20))::geometry(MultiPolygon, 32629) AS geom
FROM feuxsig.foret;
CREATE INDEX foret_affichage_geom_gist ON analyses.foret_affichage USING GIST (geom);

CREATE OR REPLACE VIEW analyses.simplification_forets AS
SELECT sum(ST_NPoints(f.geom)) AS sommets_avant, sum(ST_NPoints(a.geom)) AS sommets_apres,
       round(100 - 100.0 * sum(ST_NPoints(a.geom)) / nullif(sum(ST_NPoints(f.geom)), 0), 1) AS gain_pct
FROM feuxsig.foret f JOIN analyses.foret_affichage a USING (id_foret);

SELECT table_nom, pg_size_pretty(octets) AS taille FROM analyses.taille_tables ORDER BY octets DESC LIMIT 10;
SELECT * FROM analyses.simplification_forets;
