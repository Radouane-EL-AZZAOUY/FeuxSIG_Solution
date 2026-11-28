-- F4 · Couche H : récurrence des feux par cellule de 1 km, du vecteur au raster · It3 · A
-- Deux fonctions, réutilisées par la validation (2022 exclue), la carte finale (toutes les années)
-- et It4 (H reconstruit depuis la récurrence calculée par Sedona).

CREATE TABLE IF NOT EXISTS analyses.recurrence_1km (
  i             INT NOT NULL,          -- colonne : floor(x / 1000) en 32629
  j             INT NOT NULL,          -- ligne : floor(y / 1000)
  nb_annees     INT NOT NULL,          -- années distinctes avec au moins une détection
  nb_detections INT NOT NULL,
  PRIMARY KEY (i, j));

-- Récurrence calculée dans PostGIS ; p_annee_exclue = année réservée à la validation (NULL : toutes)
CREATE OR REPLACE FUNCTION analyses.calculer_recurrence(p_annee_exclue int DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE n bigint;
BEGIN
  TRUNCATE analyses.recurrence_1km;
  INSERT INTO analyses.recurrence_1km (i, j, nb_annees, nb_detections)
  SELECT floor(ST_X(geom) / 1000)::int, floor(ST_Y(geom) / 1000)::int,
         count(DISTINCT extract(year FROM date_acq)), count(*)
  FROM feuxsig.feu
  WHERE p_annee_exclue IS NULL OR extract(year FROM date_acq) <> p_annee_exclue
  GROUP BY 1, 2;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;

-- H : chaque cellule devient un raster aligné sur la grille de la pente (ST_AsRaster avec un raster
-- de référence), puis tout est fusionné. Source au choix : PostGIS (It3) ou Sedona (It4).
CREATE OR REPLACE FUNCTION analyses.construire_historique(p_recurrence regclass DEFAULT 'analyses.recurrence_1km')
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  DROP TABLE IF EXISTS analyses.historique;
  EXECUTE format($f$
    CREATE TABLE analyses.historique AS
    SELECT ST_Union(ST_AsRaster(ST_MakeEnvelope(r.i * 1000, r.j * 1000, (r.i + 1) * 1000, (r.j + 1) * 1000, 32629),
                                ref.rast, '8BUI', least(r.nb_annees, 255), 0), 'MAX') AS rast
    FROM %s r
    CROSS JOIN (SELECT rast FROM analyses.pente_cl LIMIT 1) AS ref $f$, p_recurrence);
END $$;

-- Carte finale : toutes les années (la validation de raster/validation.sql repasse temporairement sans 2022)
SELECT analyses.calculer_recurrence() AS cellules_avec_feu;
SELECT analyses.construire_historique();
