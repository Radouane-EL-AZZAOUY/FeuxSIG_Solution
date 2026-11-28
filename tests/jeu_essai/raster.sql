-- Jeu d'essai synthétique · rasters à 100 m, comme les produirait scripts/preparer_raster.sh · tests
-- Grille commune : 32629, pixels de 100 m alignés sur les multiples de 100 m (équivalent de gdalwarp -tap),
-- découpée à la zone d'étude (pixels extérieurs en nodata). Une seule tuile par raster.
--   mnt        : collines (pentes de 0 à plus de 30°)
--   occupation : classes WorldCover cohérentes avec le jeu vectoriel (forêts 10, eau 80, cultures 40, prairies 30)
--   population : fond de 2 habitants par pixel, 40 de plus autour de chaque douar

CREATE TEMP TABLE essai_grille AS
SELECT ST_MakeEmptyRaster(ceil((xmax - xmin) / 100)::int, ceil((ymax - ymin) / 100)::int,
                          xmin, ymax, 100, -100, 0, 0, 32629) AS rast, zone
FROM (SELECT floor(ST_XMin(geom) / 100) * 100 AS xmin, floor(ST_YMin(geom) / 100) * 100 AS ymin,
             ceil(ST_XMax(geom) / 100) * 100 AS xmax, ceil(ST_YMax(geom) / 100) * 100 AS ymax, geom AS zone
      FROM feuxsig.zone_etude) z;

DROP TABLE IF EXISTS analyses.mnt, analyses.occupation, analyses.population;

CREATE TABLE analyses.mnt AS
SELECT ST_Clip(ST_MapAlgebra(ST_AddBand(rast, '32BF'::text, 0, -9999), 1, '32BF',
                             '250 + 700 * sin([rast.x] / 15.0) * cos([rast.y] / 18.0) + 2 * [rast.x]'),
               1, zone, -9999, true) AS rast
FROM essai_grille;

CREATE TABLE analyses.occupation AS
WITH base AS (   -- prairies à l'ouest, cultures ailleurs
  SELECT ST_MapAlgebra(ST_AddBand(rast, '8BUI'::text, 1, 0), 1, '8BUI',   -- valeur initiale ≠ nodata
                       'CASE WHEN [rast.x] < 120 THEN 30 ELSE 40 END') AS rast, rast AS ref, zone
  FROM essai_grille),
foret AS (SELECT ST_AsRaster(ST_Union(f.geom), b.ref, '8BUI', 10, 0) AS rast
          FROM feuxsig.foret f, base b WHERE f.type_vegetation IN ('forest', 'scrub') GROUP BY b.ref),
eau AS (SELECT ST_AsRaster(ST_Union(e.geom), b.ref, '8BUI', 80, 0) AS rast
        FROM feuxsig.plan_eau e, base b GROUP BY b.ref),
avec_foret AS (SELECT ST_MapAlgebra(b.rast, 1, f.rast, 1, '[rast2.val]'::text, '8BUI', 'FIRST', '[rast2.val]', '[rast1.val]', 0)
                      AS rast, b.zone
               FROM base b, foret f)
SELECT ST_Clip(ST_MapAlgebra(a.rast, 1, e.rast, 1, '[rast2.val]'::text, '8BUI', 'FIRST', '[rast2.val]', '[rast1.val]', 0),
               1, a.zone, 0, true) AS rast
FROM avec_foret a, eau e;

CREATE TABLE analyses.population AS
WITH base AS (SELECT ST_AddBand(rast, '32BF'::text, 2, -1) AS rast, rast AS ref, zone FROM essai_grille),
douars AS (SELECT ST_AsRaster(ST_Union(ST_Buffer(d.geom, 300)), b.ref, '32BF', 40, 0) AS rast
           FROM feuxsig.douar d, base b GROUP BY b.ref)
SELECT ST_Clip(ST_MapAlgebra(b.rast, 1, d.rast, 1, '[rast1.val] + [rast2.val]'::text, '32BF', 'FIRST', '[rast2.val]', '[rast1.val]', -1),
               1, b.zone, -1, true) AS rast
FROM base b, douars d;

SELECT 'mnt' AS raster, ST_Width(rast) AS largeur, ST_Height(rast) AS hauteur, ST_PixelWidth(rast) AS pixel_m
FROM analyses.mnt
UNION ALL SELECT 'occupation', ST_Width(rast), ST_Height(rast), ST_PixelWidth(rast) FROM analyses.occupation
UNION ALL SELECT 'population', ST_Width(rast), ST_Height(rast), ST_PixelWidth(rast) FROM analyses.population;
