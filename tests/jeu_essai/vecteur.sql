-- Jeu d'essai synthétique · tables brutes au format d'ogr2ogr et des CSV FIRMS · tests
-- Remplace les téléchargements (≈ 750 Mo) pour tester toute la chaîne en quelques minutes :
--   JEU=essai BASE=feuxsig_essai scripts/construire_base.sh --neuve
-- Déterministe (graines fixes). Les géométries sont créées en 32629 puis stockées en 4326, comme les sources réelles.
-- Pièges volontaires : province nommée en arabe (nom français dans other_tags), un polygone invalide,
-- une population « 12 345 », des feux en double, des feux hors zone, un plan d'eau de moins de 1 ha.
-- Les tables brut.firms et brut.casernes_complement sont créées avant par sql/brut/*.sql.

DROP TABLE IF EXISTS brut.osm_limites, brut.osm_landuse, brut.osm_places, brut.osm_roads,
  brut.osm_pois, brut.osm_pois_surf, brut.osm_water;

CREATE TEMP TABLE essai_province AS
SELECT ST_Transform(ST_GeomFromText('POLYGON((-6.40 35.30, -6.05 35.36, -5.75 35.25, -5.66 35.05,
  -5.78 34.88, -6.10 34.86, -6.35 34.98, -6.40 35.30))', 4326), 32629) AS geom;

CREATE FUNCTION pg_temp.vers_4326(g geometry) RETURNS geometry LANGUAGE sql AS $$ SELECT ST_Transform(g, 4326) $$;
CREATE FUNCTION pg_temp.points(g geometry, n int, graine int)
RETURNS TABLE (num int, geom geometry) LANGUAGE sql AS $$
  SELECT (d).path[1], (d).geom FROM (SELECT ST_Dump(ST_GeneratePoints(g, n, graine)) AS d) s
$$;

-- Limites : provinces (niveau 5) et communes (niveau 8), couche multipolygons du .pbf
CREATE TABLE brut.osm_limites (ogc_fid SERIAL PRIMARY KEY, osm_id VARCHAR, osm_way_id VARCHAR, name VARCHAR,
  type VARCHAR, admin_level VARCHAR, boundary VARCHAR, other_tags VARCHAR, geom GEOMETRY(MultiPolygon, 4326));

INSERT INTO brut.osm_limites (osm_id, name, type, admin_level, boundary, other_tags, geom)
SELECT '9000001', 'إقليم العرائش', 'boundary', '5', 'administrative',
       '"name:fr"=>"Province de Larache","population"=>"496687"', ST_Multi(pg_temp.vers_4326(geom))
FROM essai_province
UNION ALL
SELECT '9000002', 'Province de Tétouan', 'boundary', '5', 'administrative', '"name:fr"=>"Province de Tétouan"',
       ST_Multi(ST_GeomFromText('POLYGON((-5.75 35.25, -5.30 35.30, -5.30 35.70, -5.80 35.60, -5.75 35.25))', 4326));

-- Communes de la province : grille de 15 km découpée par la limite (couverture complète, sans trou)
INSERT INTO brut.osm_limites (osm_id, name, type, admin_level, boundary, other_tags, geom)
SELECT (9100000 + n)::text, 'Commune ' || n, 'boundary', '8', 'administrative',
       format('"name:fr"=>"Commune essai %s","population"=>"%s"', n,
              CASE WHEN n = 1 THEN '12 345' ELSE (4000 + n * 911 % 20000)::text END),
       ST_Multi(pg_temp.vers_4326(g))
FROM (SELECT row_number() OVER (ORDER BY c.i, c.j)::int AS n,
             ST_CollectionExtract(ST_Intersection(c.geom, p.geom), 3) AS g
      FROM essai_province p CROSS JOIN LATERAL ST_SquareGrid(15000, p.geom) c
      WHERE ST_Intersects(c.geom, p.geom)) s
WHERE NOT ST_IsEmpty(g);

-- Communes voisines, dans la bande de 10 km (id_province NULL attendu)
INSERT INTO brut.osm_limites (osm_id, name, type, admin_level, boundary, other_tags, geom)
SELECT (9200000 + n)::text, 'Commune voisine ' || n, 'boundary', '8', 'administrative',
       format('"population"=>"%s"', 3000 + n * 500), ST_Multi(pg_temp.vers_4326(g))
FROM (SELECT row_number() OVER (ORDER BY c.i, c.j)::int AS n,
             ST_CollectionExtract(ST_Intersection(c.geom, b.geom), 3) AS g
      FROM (SELECT ST_Difference(ST_Buffer(geom, 8000), geom) AS geom FROM essai_province) b
      CROSS JOIN LATERAL ST_SquareGrid(30000, b.geom) c
      WHERE ST_Intersects(c.geom, b.geom)) s
WHERE NOT ST_IsEmpty(g) AND n % 3 = 0;

-- Occupation du sol : forêts, maquis, landes et cultures (exclues), plus un polygone invalide
CREATE TABLE brut.osm_landuse (ogc_fid SERIAL PRIMARY KEY, osm_id VARCHAR, code INT, fclass VARCHAR,
  name VARCHAR, geom GEOMETRY(MultiPolygon, 4326));
INSERT INTO brut.osm_landuse (osm_id, code, fclass, name, geom)
SELECT (8000000 + num)::text, 7201, (ARRAY['forest', 'forest', 'forest', 'scrub', 'heath', 'farmland'])[1 + num % 6],
       CASE WHEN num % 5 = 0 THEN 'Forêt essai ' || num END,
       ST_Multi(pg_temp.vers_4326(ST_Buffer(geom, 600 + num * 37 % 1800, 6)))
FROM pg_temp.points((SELECT geom FROM essai_province), 80, 7);
INSERT INTO brut.osm_landuse (osm_id, code, fclass, name, geom)
VALUES ('8999999', 7201, 'forest', 'Forêt papillon (invalide)',
        ST_Multi(ST_GeomFromText('POLYGON((-6.00 35.10, -5.98 35.12, -5.98 35.10, -6.00 35.12, -6.00 35.10))', 4326)));

-- Lieux : douars (village, hamlet, locality, isolated_dwelling) et villes (exclues)
CREATE TABLE brut.osm_places (ogc_fid SERIAL PRIMARY KEY, osm_id VARCHAR, code INT, fclass VARCHAR,
  population INT, name VARCHAR, geom GEOMETRY(Point, 4326));
INSERT INTO brut.osm_places (osm_id, code, fclass, population, name, geom)
SELECT (7000000 + num)::text, 1030,
       (ARRAY['village', 'hamlet', 'hamlet', 'locality', 'isolated_dwelling', 'town'])[1 + num % 6],
       50 + num * 13 % 900, 'Douar essai ' || num, pg_temp.vers_4326(geom)
FROM pg_temp.points((SELECT ST_Buffer(geom, -300) FROM essai_province), 400, 11);

-- Routes : segments entre points successifs
CREATE TABLE brut.osm_roads (ogc_fid SERIAL PRIMARY KEY, osm_id VARCHAR, code INT, fclass VARCHAR, name VARCHAR,
  ref VARCHAR, oneway VARCHAR, maxspeed INT, layer INT, bridge VARCHAR, tunnel VARCHAR,
  geom GEOMETRY(MultiLineString, 4326));
INSERT INTO brut.osm_roads (osm_id, code, fclass, name, geom)
SELECT (6000000 + a.num)::text, 5111, (ARRAY['primary', 'secondary', 'tertiary', 'track', 'residential'])[1 + a.num % 5],
       'Route essai ' || a.num, ST_Multi(pg_temp.vers_4326(ST_MakeLine(a.geom, b.geom)))
FROM pg_temp.points((SELECT geom FROM essai_province), 60, 13) a
JOIN pg_temp.points((SELECT geom FROM essai_province), 60, 13) b ON b.num = a.num + 1;

-- Points d'intérêt : casernes (points et un bâtiment) et autres POI
CREATE TABLE brut.osm_pois (ogc_fid SERIAL PRIMARY KEY, osm_id VARCHAR, code INT, fclass VARCHAR, name VARCHAR,
  geom GEOMETRY(Point, 4326));
INSERT INTO brut.osm_pois (osm_id, code, fclass, name, geom)
SELECT (5000000 + num)::text, 2000, CASE WHEN num <= 4 THEN 'fire_station' ELSE 'school' END,
       CASE WHEN num <= 4 THEN 'Protection civile ' || num ELSE 'École ' || num END, pg_temp.vers_4326(geom)
FROM pg_temp.points((SELECT geom FROM essai_province), 12, 17);

CREATE TABLE brut.osm_pois_surf (ogc_fid SERIAL PRIMARY KEY, osm_id VARCHAR, code INT, fclass VARCHAR, name VARCHAR,
  geom GEOMETRY(MultiPolygon, 4326));
INSERT INTO brut.osm_pois_surf (osm_id, code, fclass, name, geom)
SELECT (5100000 + num)::text, 2000, CASE WHEN num = 1 THEN 'fire_station' ELSE 'hospital' END, 'Bâtiment ' || num,
       ST_Multi(pg_temp.vers_4326(ST_Buffer(geom, 40, 1)))
FROM pg_temp.points((SELECT geom FROM essai_province), 3, 19);

-- Eau : retenues (≥ 1 ha), une mare de moins de 1 ha et une rivière (exclues)
CREATE TABLE brut.osm_water (ogc_fid SERIAL PRIMARY KEY, osm_id VARCHAR, code INT, fclass VARCHAR, name VARCHAR,
  geom GEOMETRY(MultiPolygon, 4326));
INSERT INTO brut.osm_water (osm_id, code, fclass, name, geom)
SELECT (4000000 + num)::text, 8200, CASE num WHEN 7 THEN 'river' ELSE (ARRAY['reservoir', 'water'])[1 + num % 2] END,
       'Retenue essai ' || num, ST_Multi(pg_temp.vers_4326(ST_Buffer(geom, CASE num WHEN 6 THEN 30 ELSE 300 + num * 90 END)))
FROM pg_temp.points((SELECT geom FROM essai_province), 7, 23);

-- Détections FIRMS 2012-2025 : surtout en forêt et en été (juillet 2022 bien fourni pour le rejeu),
-- une part dans les cultures, quelques-unes hors zone, et des doublons
CREATE TEMP TABLE essai_forets AS
SELECT ST_Union(ST_Transform(geom, 32629)) AS geom FROM brut.osm_landuse WHERE fclass IN ('forest', 'scrub') AND ST_IsValid(geom);

INSERT INTO brut.firms (latitude, longitude, bright_ti4, scan, track, acq_date, acq_time, satellite, instrument,
                        confidence, version, bright_ti5, frp, daynight, type)
SELECT ST_Y(p), ST_X(p), 330 + n % 40, 0.4, 0.4,
       make_date(a, CASE WHEN a = 2022 AND n % 3 = 0 THEN 7 ELSE 6 + n % 4 END, 1 + n * 7 % 28),
       CASE WHEN n % 2 = 0 THEN (1 + n % 3) * 100 + n * 7 % 60 ELSE (12 + n % 2) * 100 + n * 11 % 60 END,
       'N', 'VIIRS', (ARRAY['n', 'l', 'h'])[1 + n % 3], '2', 290 + n % 10, round((1 + n * 3 % 50)::numeric, 1),
       CASE WHEN n % 2 = 0 THEN 'N' ELSE 'D' END, 0
FROM generate_series(2012, 2025) a
CROSS JOIN LATERAL (
  SELECT num AS n, pg_temp.vers_4326(geom) AS p FROM pg_temp.points((SELECT geom FROM essai_forets), 90 + a % 5 * 10, a)
  UNION ALL
  SELECT 1000 + num, pg_temp.vers_4326(geom) FROM pg_temp.points((SELECT geom FROM essai_province), 40, a + 100)
  UNION ALL
  SELECT 2000 + num, ST_SetSRID(ST_MakePoint(-4.5 - num * 0.01, 34.0), 4326) FROM generate_series(1, 5) num) d;

INSERT INTO brut.firms SELECT * FROM brut.firms ORDER BY acq_date, acq_time LIMIT 25;   -- doublons

-- Une caserne saisie à la main
INSERT INTO brut.casernes_complement (nom, latitude, longitude, source)
SELECT 'Caserne saisie essai', ST_Y(p), ST_X(p), 'jeu d''essai'
FROM (SELECT pg_temp.vers_4326(ST_PointOnSurface(geom)) AS p FROM essai_province) s;

SELECT 'osm_limites' AS table_brute, count(*) FROM brut.osm_limites
UNION ALL SELECT 'osm_landuse', count(*) FROM brut.osm_landuse
UNION ALL SELECT 'osm_places', count(*) FROM brut.osm_places
UNION ALL SELECT 'osm_roads', count(*) FROM brut.osm_roads
UNION ALL SELECT 'osm_water', count(*) FROM brut.osm_water
UNION ALL SELECT 'firms', count(*) FROM brut.firms;
