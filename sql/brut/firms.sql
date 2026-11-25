-- F1 · Table d'accueil des CSV FIRMS VIIRS · It1 · A
-- Colonnes des CSV annuels par pays et de l'archive ; l'import (scripts/importer_firms.sh)
-- lit l'en-tête de chaque fichier, donc l'ordre des colonnes peut varier d'un fichier à l'autre.
-- Une table brute par capteur : MODIS aurait d'autres colonnes (brightness, bright_t31).
DROP TABLE IF EXISTS brut.firms;
CREATE TABLE brut.firms (
  latitude   DOUBLE PRECISION,
  longitude  DOUBLE PRECISION,
  bright_ti4 REAL,
  scan       REAL,
  track      REAL,
  acq_date   DATE,
  acq_time   INT,
  satellite  TEXT,
  instrument TEXT,
  confidence TEXT,
  version    TEXT,
  bright_ti5 REAL,
  frp        REAL,
  daynight   TEXT,
  type       INT);
