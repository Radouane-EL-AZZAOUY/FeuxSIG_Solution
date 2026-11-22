-- Socle · extensions et schémas · It0 · B
-- Rejouable : tout est en IF NOT EXISTS.
--   brut    : imports tels quels, SRID d'origine, jamais retouchés à la main
--   feuxsig : modèle GeoUML, données propres en 32629
--   analyses : résultats recalculables (tables, rasters, vues)

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS postgis_raster;

CREATE SCHEMA IF NOT EXISTS brut;
CREATE SCHEMA IF NOT EXISTS feuxsig;
CREATE SCHEMA IF NOT EXISTS analyses;

COMMENT ON SCHEMA brut    IS 'Imports tels quels, SRID d''origine, jamais modifiés à la main';
COMMENT ON SCHEMA feuxsig IS 'Modèle GeoUML : données propres, SRID 32629';
COMMENT ON SCHEMA analyses IS 'Résultats recalculables : tables, rasters, vues, mesures';
