-- F1 · Modèle GeoUML (schéma feuxsig) et fonctions utilitaires · It1 · B
-- Rejouable : CREATE … IF NOT EXISTS et CREATE OR REPLACE ; aucune donnée n'est effacée ici.
-- Aucun index spatial avant It2 (mesures avant / après index).
-- Changement par rapport au cahier des charges : point_eau devient plan_eau (polygone et surface),
-- car OSM décrit des lacs et des retenues.

-- =====================================================================================
-- Fonctions utilitaires : une seule définition de chaque conversion, partagée par
-- 02_transformer.sql (It1), le consommateur Kafka (It5) et les analyses.
-- =====================================================================================

-- Surface quelconque (SRID d'origine) → MultiPolygon valide en 32629
CREATE OR REPLACE FUNCTION feuxsig.en_surface(g geometry)
RETURNS geometry(MultiPolygon, 32629) LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_Transform(g, 32629)), 3))::geometry(MultiPolygon, 32629)
$$;

-- Ligne quelconque → MultiLineString valide en 32629
CREATE OR REPLACE FUNCTION feuxsig.en_lignes(g geometry)
RETURNS geometry(MultiLineString, 32629) LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_Transform(g, 32629)), 2))::geometry(MultiLineString, 32629)
$$;

-- Point ou surface → point représentatif en 32629 (un bâtiment devient un point à l'intérieur)
CREATE OR REPLACE FUNCTION feuxsig.en_point(g geometry)
RETURNS geometry(Point, 32629) LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT (CASE WHEN ST_Dimension(g) = 0 THEN ST_Transform(g, 32629)
               ELSE ST_PointOnSurface(ST_Transform(g, 32629)) END)::geometry(Point, 32629)
$$;

-- Longitude, latitude en degrés (FIRMS, Kafka, saisie manuelle) → point en 32629
CREATE OR REPLACE FUNCTION feuxsig.point_lonlat(lon double precision, lat double precision)
RETURNS geometry(Point, 32629) LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT ST_Transform(ST_SetSRID(ST_MakePoint(lon, lat), 4326), 32629)::geometry(Point, 32629)
$$;

-- Heure FIRMS « hhmm » en entier (1326, 49) → time UTC
CREATE OR REPLACE FUNCTION feuxsig.heure_firms(hhmm integer)
RETURNS time LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT make_time(hhmm / 100, hhmm % 100, 0)
$$;

-- Valeur d'une balise OSM dans la colonne other_tags d'ogr2ogr ("cle"=>"valeur",...)
CREATE OR REPLACE FUNCTION feuxsig.balise_osm(tags text, cle text)
RETURNS text LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT (regexp_match(tags, '"' || cle || '"=>"((?:[^"\\]|\\.)*)"'))[1]
$$;

-- =====================================================================================
-- Tables du modèle
-- =====================================================================================

CREATE TABLE IF NOT EXISTS feuxsig.province (
  id_province SERIAL PRIMARY KEY,
  nom         TEXT NOT NULL,
  osm_id      TEXT,
  geom        GEOMETRY(MultiPolygon, 32629) NOT NULL);

-- Province + 10 km : emprise de tous les filtres (une seule ligne)
CREATE TABLE IF NOT EXISTS feuxsig.zone_etude (
  id_zone     SMALLINT PRIMARY KEY DEFAULT 1 CHECK (id_zone = 1),
  marge_m     REAL NOT NULL,
  geom        GEOMETRY(MultiPolygon, 32629) NOT NULL);

CREATE TABLE IF NOT EXISTS feuxsig.commune (
  id_commune      SERIAL PRIMARY KEY,
  nom             TEXT NOT NULL,
  osm_id          TEXT,
  population_2014 INT,
  id_province     INT REFERENCES feuxsig.province,  -- NULL hors province (bande de 10 km)
  geom            GEOMETRY(MultiPolygon, 32629) NOT NULL);

CREATE TABLE IF NOT EXISTS feuxsig.douar (
  id_douar   SERIAL PRIMARY KEY,
  osm_id     TEXT,
  nom        TEXT,
  type_lieu  TEXT,
  id_commune INT REFERENCES feuxsig.commune,
  geom       GEOMETRY(Point, 32629) NOT NULL);

CREATE TABLE IF NOT EXISTS feuxsig.foret (
  id_foret        SERIAL PRIMARY KEY,
  osm_id          TEXT,
  nom             TEXT,
  type_vegetation TEXT,
  geom            GEOMETRY(MultiPolygon, 32629) NOT NULL);

CREATE TABLE IF NOT EXISTS feuxsig.route (
  id_route   SERIAL PRIMARY KEY,
  osm_id     TEXT,
  nom        TEXT,
  type_route TEXT,
  geom       GEOMETRY(MultiLineString, 32629) NOT NULL);

CREATE TABLE IF NOT EXISTS feuxsig.caserne (
  id_caserne SERIAL PRIMARY KEY,
  nom        TEXT,
  source     TEXT NOT NULL CHECK (source IN ('osm', 'manuel')),
  reference  TEXT,                                   -- osm:<id> ou référence de la saisie manuelle
  geom       GEOMETRY(Point, 32629) NOT NULL);

CREATE TABLE IF NOT EXISTS feuxsig.plan_eau (
  id_plan_eau SERIAL PRIMARY KEY,
  osm_id      TEXT,
  nom         TEXT,
  type        TEXT,
  surface_m2  REAL,
  geom        GEOMETRY(MultiPolygon, 32629) NOT NULL);

-- Détections de feux, partitionnées par année d'acquisition (élagage mesuré en It6)
CREATE TABLE IF NOT EXISTS feuxsig.feu (
  id_feu     BIGSERIAL,
  date_acq   DATE NOT NULL,
  heure_acq  TIME NOT NULL,                          -- UTC, comme dans FIRMS
  satellite  TEXT,
  instrument TEXT,
  confiance  TEXT,
  frp        REAL,
  jour_nuit  CHAR(1),
  lat_src    DOUBLE PRECISION NOT NULL,
  lon_src    DOUBLE PRECISION NOT NULL,
  geom       GEOMETRY(Point, 32629) NOT NULL,
  PRIMARY KEY (id_feu, date_acq),
  UNIQUE (date_acq, heure_acq, satellite, lat_src, lon_src)  -- empêche les doublons
) PARTITION BY RANGE (date_acq);

DO $$ BEGIN
  FOR a IN 2012..2027 LOOP   -- 2027 : le mode API de It5 tourne encore début 2027
    EXECUTE format('CREATE TABLE IF NOT EXISTS feuxsig.feu_%s PARTITION OF feuxsig.feu
                    FOR VALUES FROM (%L) TO (%L)', a, make_date(a, 1, 1), make_date(a + 1, 1, 1));
  END LOOP;
END $$;

CREATE TABLE IF NOT EXISTS feuxsig.alerte (
  id_feu      BIGINT,
  date_acq    DATE,
  id_douar    INT REFERENCES feuxsig.douar,
  distance_m  REAL,
  date_alerte TIMESTAMPTZ DEFAULT now(),
  PRIMARY KEY (id_feu, date_acq, id_douar),
  FOREIGN KEY (id_feu, date_acq) REFERENCES feuxsig.feu (id_feu, date_acq));

COMMENT ON TABLE feuxsig.zone_etude IS 'Province étudiée et bande de marge_m mètres : emprise de tous les filtres';
COMMENT ON TABLE feuxsig.feu        IS 'Détections FIRMS VIIRS ; une partition par année (feu_AAAA)';
COMMENT ON TABLE feuxsig.alerte     IS 'Douar à moins de 2 km d''une détection (It5)';
