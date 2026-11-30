-- Big Data · cohérence Sedona / PostGIS et couche H reconstruite depuis Sedona · It4 · B
-- Préalable : sedona/01_recurrence.py a écrit analyses.recurrence_1km_sedona ; It3 a laissé la carte finale
-- (analyses.recurrence_1km calculée sur toutes les années, mêmes zone et capteur).

CREATE TABLE IF NOT EXISTS analyses.coherence_sedona (
  id               SERIAL PRIMARY KEY,
  differences      BIGINT NOT NULL,   -- cellules (i, j, nb_annees) présentes d'un seul côté
  h_identique      BOOLEAN NOT NULL,  -- même répartition ST_ValueCount de H, quelle que soit la source
  reprojection_m   DOUBLE PRECISION,  -- écart entre le point de test reprojeté par Sedona et par PostGIS
  calcule_le       TIMESTAMPTZ NOT NULL DEFAULT now());

CREATE OR REPLACE FUNCTION analyses.repartition_h()
RETURNS TABLE (valeur double precision, pixels bigint) LANGUAGE sql STABLE AS $$
  SELECT (vc).value, (vc).count FROM (SELECT ST_ValueCount(rast, 1) AS vc FROM analyses.historique) s
$$;

CREATE OR REPLACE FUNCTION analyses.verifier_sedona()
RETURNS analyses.coherence_sedona LANGUAGE plpgsql AS $$
DECLARE
  diff bigint;
  identique boolean;
  ecart double precision;
  c analyses.coherence_sedona;
BEGIN
  SELECT count(*) INTO diff FROM (
    (SELECT i, j, nb_annees FROM analyses.recurrence_1km EXCEPT SELECT i, j, nb_annees FROM analyses.recurrence_1km_sedona)
    UNION ALL
    (SELECT i, j, nb_annees FROM analyses.recurrence_1km_sedona EXCEPT SELECT i, j, nb_annees FROM analyses.recurrence_1km)) d;

  -- H depuis PostGIS, puis depuis Sedona : même répartition attendue ; on termine sur H depuis PostGIS
  DROP TABLE IF EXISTS h_postgis;
  CREATE TEMP TABLE h_postgis ON COMMIT DROP AS SELECT * FROM analyses.repartition_h();
  PERFORM analyses.construire_historique('analyses.recurrence_1km_sedona');
  SELECT NOT EXISTS ((SELECT * FROM h_postgis EXCEPT SELECT * FROM analyses.repartition_h())
                     UNION ALL (SELECT * FROM analyses.repartition_h() EXCEPT SELECT * FROM h_postgis))
    INTO identique;
  PERFORM analyses.construire_historique();

  SELECT ST_Distance(ST_GeomFromText(wkt, 32629), ST_Transform(ST_SetSRID(ST_MakePoint(lon, lat), 4326), 32629))
    INTO ecart FROM analyses.sedona_reprojection LIMIT 1;

  INSERT INTO analyses.coherence_sedona (differences, h_identique, reprojection_m)
  VALUES (diff, identique, ecart) RETURNING * INTO c;
  RETURN c;
END $$;

SELECT differences, h_identique, round(reprojection_m::numeric, 3) AS reprojection_m FROM analyses.verifier_sedona();
