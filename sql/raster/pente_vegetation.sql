-- F4 · Couches P (pente) et V (végétation) en classes 1 à 4, sur la grille commune de 100 m · It3 · B
-- Entrées : analyses.mnt et analyses.occupation (scripts/importer_raster.sh), une tuile chacune.
-- Syntaxe des intervalles de ST_Reclass : https://postgis.net/docs/RT_ST_Reclass.html

-- P : pente en degrés puis classes ; crochet [ = borne incluse, donc [0-10) garde les pixels plats
DROP TABLE IF EXISTS analyses.pente_cl;
CREATE TABLE analyses.pente_cl AS
SELECT ST_Reclass(ST_Slope(rast, 1, '32BF', 'DEGREES'), 1,
                  '[0-10):1, [10-20):2, [20-30):3, [30-90]:4', '8BUI', 0) AS rast
FROM analyses.mnt;

-- V : classes WorldCover → combustibilité
--   10 arbres, 20 arbustes → 4 · 30 prairies → 3 · 40 cultures → 2
--   50 bâti, 60 sol nu, 90 zones humides, 95 mangroves, 100 mousses → 1 · 80 eau → 0 (sans risque, nodata)
DROP TABLE IF EXISTS analyses.vegetation_cl;
CREATE TABLE analyses.vegetation_cl AS
SELECT ST_Reclass(rast, 1, '10:4, 20:4, 30:3, 40:2, 50:1, 60:1, 70:1, 80:0, 90:1, 95:1, 100:1',
                  '8BUI', 0) AS rast
FROM analyses.occupation;

SELECT 'pente_cl' AS couche, (vc).value AS classe, (vc).count AS pixels
FROM (SELECT ST_ValueCount(rast, 1) AS vc FROM analyses.pente_cl) s
UNION ALL
SELECT 'vegetation_cl', (vc).value, (vc).count
FROM (SELECT ST_ValueCount(rast, 1) AS vc FROM analyses.vegetation_cl) s
ORDER BY 1, 2;
