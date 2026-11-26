-- F3 · Historique des feux : par forêt et par année, zones détectées, routes coupées (DE-9IM) · It2 · B
-- Vues pour les résultats légers (toujours à jour), table pour les zones détectées (union coûteuse).

-- 1. Feux par année et par forêt (ST_Within)
CREATE OR REPLACE VIEW analyses.feux_par_foret AS
SELECT extract(year FROM f.date_acq)::int AS annee, fo.id_foret, fo.nom, fo.type_vegetation, count(*) AS nb_feux
FROM feuxsig.feu f JOIN feuxsig.foret fo ON ST_Within(f.geom, fo.geom)
GROUP BY 1, 2, 3, 4;

-- 2. Part des détections hors forêt, par année (souvent des brûlages agricoles)
CREATE OR REPLACE VIEW analyses.part_hors_foret AS
SELECT extract(year FROM f.date_acq)::int AS annee,
       count(*) AS detections,
       round(avg((NOT EXISTS (SELECT 1 FROM feuxsig.foret fo WHERE ST_Within(f.geom, fo.geom)))::int), 3)
         AS part_hors_foret
FROM feuxsig.feu f
GROUP BY 1;

-- 3. Zones détectées par année : union des pixels VIIRS (tampon de 187 m = moitié d'un pixel de 375 m).
--    C'est la surface détectée, pas la surface brûlée exacte.
CREATE TABLE IF NOT EXISTS analyses.zones_detectees (
  annee      INT PRIMARY KEY,
  surface_ha REAL NOT NULL,
  geom       GEOMETRY(MultiPolygon, 32629) NOT NULL);
TRUNCATE analyses.zones_detectees;   -- vider plutôt que supprimer : les vues qui en dépendent restent

INSERT INTO analyses.zones_detectees (annee, surface_ha, geom)
SELECT annee, ST_Area(geom) / 10000, geom
FROM (SELECT extract(year FROM date_acq)::int AS annee,
             ST_Multi(ST_Union(ST_Buffer(geom, 187)))::geometry(MultiPolygon, 32629) AS geom
      FROM feuxsig.feu GROUP BY 1) z;
CREATE INDEX IF NOT EXISTS zones_detectees_geom_gist ON analyses.zones_detectees USING GIST (geom);
ANALYZE analyses.zones_detectees;

-- 4. Routes qui traversent une zone détectée (ST_Crosses : la route entre dans la zone et en ressort)
CREATE OR REPLACE VIEW analyses.routes_coupees AS
SELECT z.annee, r.id_route, r.nom, r.type_route,
       ST_Relate(r.geom, z.geom) AS matrice_de9im
FROM analyses.zones_detectees z JOIN feuxsig.route r ON ST_Crosses(r.geom, z.geom);

-- Lecture d'une matrice DE-9IM (ligne / surface), par exemple 1010F0212 :
--   position 1 (intérieur ∩ intérieur) = 1 et position 3 (intérieur ∩ extérieur) = 1
--   => la route a une partie dans la zone et une partie dehors : motif T*T****** de ST_Crosses.
SELECT annee, nom, type_route, matrice_de9im FROM analyses.routes_coupees ORDER BY annee DESC LIMIT 1;
