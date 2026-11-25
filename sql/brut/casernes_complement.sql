-- F1 · Casernes absentes d'OSM, saisies à la main dans donnees/casernes_complement.csv · It1 · A
DROP TABLE IF EXISTS brut.casernes_complement;
CREATE TABLE brut.casernes_complement (
  nom       TEXT NOT NULL,
  latitude  DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  source    TEXT NOT NULL);   -- d'où vient l'information : URL, document, appel
