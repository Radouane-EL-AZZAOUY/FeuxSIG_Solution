-- F4 · Carte de risque : combinaison pondérée de P, V et H par ST_MapAlgebra · It3 · A
-- Les trois couches partagent exactement la même grille (32629, 100 m, même alignement) :
-- c'est la condition pour que ST_MapAlgebra les combine pixel à pixel.

-- Pondération : risque = arrondi(0,3 P + 0,4 V + 0,3 H), classes 1 (faible) à 4 (critique)
CREATE OR REPLACE FUNCTION analyses.classe_risque(p double precision, v double precision, n double precision)
RETURNS double precision LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  SELECT CASE WHEN p IS NULL OR v IS NULL THEN NULL                -- hors zone ou eau
              ELSE round(0.3 * p + 0.4 * v
                         + 0.3 * CASE WHEN coalesce(n, 0) = 0 THEN 1   -- H : années avec feu → classe
                                      WHEN n = 1 THEN 2
                                      WHEN n <= 3 THEN 3
                                      ELSE 4 END) END
$$;

-- Fonction de rappel de ST_MapAlgebra : value[k][1][1] = pixel de la k-ième couche
CREATE OR REPLACE FUNCTION analyses.risque_pondere(value double precision[][][], pos integer[][], VARIADIC userargs text[])
RETURNS double precision LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  SELECT analyses.classe_risque(value[1][1][1], value[2][1][1], value[3][1][1])
$$;

CREATE OR REPLACE FUNCTION analyses.calculer_risque()
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF NOT (SELECT ST_SameAlignment(p.rast, v.rast) AND ST_SameAlignment(p.rast, h.rast)
          FROM analyses.pente_cl p, analyses.vegetation_cl v, analyses.historique h) THEN
    RAISE EXCEPTION 'P, V et H ne sont pas alignés : refaire scripts/preparer_raster.sh';
  END IF;
  -- Sans risque (hors zone, eau) = nodata 255 et non 0 : un 0 ressemble à une valeur, et le pilote PostGIS raster
  -- de QGIS le convertit en 1, ce qui peignait la mer en « faible ». 255 reste hors de la palette des classes 1 à 4.
  DROP TABLE IF EXISTS analyses.risque;
  CREATE TABLE analyses.risque AS
  SELECT ST_SetBandNoDataValue(
           ST_MapAlgebra(
             ST_SetBandNoDataValue(
               ST_MapAlgebra(ARRAY[ROW(p.rast, 1), ROW(v.rast, 1), ROW(h.rast, 1)]::rastbandarg[],
                             'analyses.risque_pondere(double precision[], integer[], text[])'::regprocedure,
                             '8BUI', 'FIRST'),   -- emprise de P : H ne couvre que les cellules avec feu
               1, 0),                            -- les pixels sans résultat sortent à 0
             1, '8BUI', '[rast]', 255),          -- recopiés, nodata réécrit en 255
           1, 255) AS rast
  FROM analyses.pente_cl p, analyses.vegetation_cl v, analyses.historique h;
  -- Métadonnées dans raster_columns (nodata, résolution, emprise) pour QGIS et les autres clients
  PERFORM AddRasterConstraints(rastschema => 'analyses', rasttable => 'risque', rastcolumn => 'rast');
END $$;

SELECT analyses.calculer_risque();

-- Répartition des pixels par classe
SELECT (vc).value AS classe, (vc).count AS pixels
FROM (SELECT ST_ValueCount(rast, 1) AS vc FROM analyses.risque) s ORDER BY 1;
