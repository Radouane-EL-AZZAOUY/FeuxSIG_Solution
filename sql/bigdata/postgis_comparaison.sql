-- Big Data · la même jointure points × régions dans PostGIS seul, pour comparer avec Sedona (T4.9) · It4 · A et B
-- Préalable : scripts/importer_firms_med.sh (brut.firms_med, brut.regions_med).
SELECT set_config('feuxsig.machine', :'machine', false) AS machine \gset

ALTER TABLE brut.firms_med ADD COLUMN IF NOT EXISTS geom geometry(Point, 4326);
UPDATE brut.firms_med SET geom = ST_SetSRID(ST_MakePoint(longitude, latitude), 4326) WHERE geom IS NULL;
CREATE INDEX IF NOT EXISTS firms_med_geom_gist ON brut.firms_med USING GIST (geom);
CREATE INDEX IF NOT EXISTS regions_med_geom_gist ON brut.regions_med USING GIST (geom);
ANALYZE brut.firms_med, brut.regions_med;

SELECT code, etat, temps_ms, noeuds, volume
FROM analyses.mesurer('S1', 'PostGIS indexé', $q$
  SELECT r.admin, r.name, extract(year FROM f.acq_date) AS annee, count(*)
  FROM brut.regions_med r JOIN brut.firms_med f ON ST_Contains(r.geom, f.geom)
  GROUP BY 1, 2, 3 $q$, analyses.volume('{brut.firms_med, brut.regions_med}'));
