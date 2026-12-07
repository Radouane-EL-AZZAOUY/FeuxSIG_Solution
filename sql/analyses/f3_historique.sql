-- F3 · Historique des feux : par forêt et par année, zones détectées, routes coupées (DE-9IM),
--      longueur de routes dans les zones (ST_Length, ST_Intersection) · It2 · B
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

-- 4. Zones découpées en morceaux de 256 sommets au plus (ST_Subdivide). Chaque zone annuelle est un multipolygone
--    géant qui couvre presque toute la province : son index GiST ne trie rien et chaque route le teste en entier
--    (58 s pour une seule année sur les données réelles). Sur les morceaux, l'index retrouve tout de suite les routes voisines.
CREATE TABLE IF NOT EXISTS analyses.zones_detectees_morceaux (
  annee INT NOT NULL,
  geom  GEOMETRY(MultiPolygon, 32629) NOT NULL);
TRUNCATE analyses.zones_detectees_morceaux;   -- vider plutôt que supprimer : les vues routes_* en dépendent
INSERT INTO analyses.zones_detectees_morceaux (annee, geom)
SELECT annee, ST_Multi(ST_Subdivide(geom, 256)) FROM analyses.zones_detectees;
CREATE INDEX IF NOT EXISTS zones_detectees_morceaux_geom_gist ON analyses.zones_detectees_morceaux USING GIST (geom);
ANALYZE analyses.zones_detectees_morceaux;

-- 5. Zone locale de chaque route : l'union des seuls morceaux qu'elle touche, par année. Elle contient toute la
--    partie de la zone que la route rencontre, donc les calculs des vues 6 et 7 sont les mêmes qu'avec la zone
--    entière (vérifié : 54 routes coupées en 2025 dans les deux cas), en 1 s pour les 14 années au lieu de plus de 10 min.
CREATE OR REPLACE VIEW analyses.routes_zone_locale AS
SELECT m.annee, r.id_route, ST_Union(m.geom) AS zone_locale
FROM analyses.zones_detectees_morceaux m JOIN feuxsig.route r ON ST_Intersects(r.geom, m.geom)
GROUP BY m.annee, r.id_route;

-- 6. Routes qui traversent une zone détectée (ST_Crosses : la route entre dans la zone et en ressort).
CREATE OR REPLACE VIEW analyses.routes_coupees AS
SELECT c.annee, r.id_route, r.nom, r.type_route,
       ST_Relate(r.geom, c.zone_locale) AS matrice_de9im
FROM analyses.routes_zone_locale c
JOIN feuxsig.route r USING (id_route)
WHERE ST_Crosses(r.geom, c.zone_locale);

-- 7. Longueur de routes dans les zones détectées, par année et type de route : ST_Length de la partie commune
--    (ST_Intersection) entre la route et sa zone locale, rapportée à la longueur de tout le réseau de ce type.
--    Une route qui ne fait que toucher la zone (intersection réduite à un point, longueur nulle) n'est pas comptée.
CREATE OR REPLACE VIEW analyses.routes_dans_zones AS
WITH troncons AS (
  SELECT c.annee, r.type_route, ST_Length(ST_Intersection(r.geom, c.zone_locale)) AS longueur_m
  FROM analyses.routes_zone_locale c JOIN feuxsig.route r USING (id_route)),
reseau AS (
  SELECT type_route, sum(ST_Length(geom)) AS longueur_m FROM feuxsig.route GROUP BY type_route)
SELECT t.annee, t.type_route, count(*) AS routes,
       round((sum(t.longueur_m) / 1000)::numeric, 2) AS longueur_km,
       round((100 * sum(t.longueur_m) / max(n.longueur_m))::numeric, 2) AS part_reseau_pct
FROM troncons t JOIN reseau n ON n.type_route IS NOT DISTINCT FROM t.type_route
WHERE t.longueur_m > 0
GROUP BY t.annee, t.type_route;

-- Lecture d'une matrice DE-9IM (ligne / surface), par exemple 1010F0212 :
--   position 1 (intérieur ∩ intérieur) = 1 et position 3 (intérieur ∩ extérieur) = 1
--   => la route a une partie dans la zone et une partie dehors : motif T*T****** de ST_Crosses.
SELECT annee, nom, type_route, matrice_de9im FROM analyses.routes_coupees ORDER BY annee DESC LIMIT 1;

-- Années où les zones détectées recouvrent le plus de routes
SELECT annee, sum(routes) AS routes, sum(longueur_km) AS longueur_km
FROM analyses.routes_dans_zones GROUP BY annee ORDER BY longueur_km DESC LIMIT 3;
