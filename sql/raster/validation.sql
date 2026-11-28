-- F4 · Validation de la carte de risque sur les feux de 2022, qu'elle n'a jamais vus · It3 · A et B
-- 1. H est recalculé sans 2022, puis la carte et les douars ; 2. on mesure la part des feux de 2022
-- (à moins de 1 km d'une forêt : les brûlages agricoles sont écartés) qui tombent en classe 3 ou 4,
-- et la part de surface en classe 3 ou 4 ; 3. on revient à la carte finale (toutes les années).
-- Lecture : 30 % de surface en 3-4 mais 70 % des feux de 2022 => gain 70 / 30 ≈ 2,3.

CREATE TABLE IF NOT EXISTS analyses.validation (
  annee_test          INT PRIMARY KEY,
  feux_test           BIGINT,
  part_feux_classe_3_4 NUMERIC,
  part_surface_3_4    NUMERIC,
  gain                NUMERIC,
  calcule_le          TIMESTAMPTZ NOT NULL DEFAULT now());

CREATE OR REPLACE FUNCTION analyses.valider_annee(p_annee int)
RETURNS analyses.validation LANGUAGE plpgsql AS $$
DECLARE v analyses.validation;
BEGIN
  PERFORM analyses.calculer_recurrence(p_annee);
  PERFORM analyses.construire_historique();
  PERFORM analyses.calculer_risque();

  WITH feux_test AS (
    SELECT f.geom FROM feuxsig.feu f
    WHERE f.date_acq >= make_date(p_annee, 1, 1) AND f.date_acq < make_date(p_annee + 1, 1, 1)
      AND EXISTS (SELECT 1 FROM feuxsig.foret fo WHERE ST_DWithin(f.geom, fo.geom, 1000))),
  feux AS (
    SELECT count(*) AS n, avg((ST_Value(r.rast, x.geom) >= 3)::int) AS part
    FROM feux_test x JOIN analyses.risque r ON ST_Intersects(r.rast, x.geom)),
  surface AS (
    SELECT sum((vc).count) FILTER (WHERE (vc).value >= 3)::numeric / nullif(sum((vc).count), 0) AS part
    FROM (SELECT ST_ValueCount(rast, 1) AS vc FROM analyses.risque) s)
  INSERT INTO analyses.validation (annee_test, feux_test, part_feux_classe_3_4, part_surface_3_4, gain)
  SELECT p_annee, feux.n, round(feux.part, 3), round(surface.part, 3), round(feux.part / nullif(surface.part, 0), 2)
  FROM feux, surface
  ON CONFLICT (annee_test) DO UPDATE SET feux_test = EXCLUDED.feux_test,
    part_feux_classe_3_4 = EXCLUDED.part_feux_classe_3_4, part_surface_3_4 = EXCLUDED.part_surface_3_4,
    gain = EXCLUDED.gain, calcule_le = now()
  RETURNING * INTO v;

  -- Retour à la carte finale, construite avec toutes les années
  PERFORM analyses.calculer_recurrence();
  PERFORM analyses.construire_historique();
  PERFORM analyses.calculer_risque();
  PERFORM analyses.classer_douars();
  RETURN v;
END $$;

SELECT annee_test, feux_test, part_feux_classe_3_4, part_surface_3_4, gain FROM analyses.valider_annee(2022);
