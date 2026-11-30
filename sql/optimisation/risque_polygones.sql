-- F6 · Carte de risque vectorisée pour la diffusion en tuiles · It6 · B
-- Polygonisation (ST_DumpAsPolygons), fusion par classe, puis découpe en morceaux de 256 sommets au plus
-- (ST_Subdivide) : une tuile ne lit que les morceaux qu'elle touche, au lieu de quatre géométries géantes.
-- Des pixels qui ne se touchent que par un coin donnent des polygones invalides : ST_MakeValid, puis union
-- sur une grille de 1 m (sans perte : les coins des pixels sont sur la grille de 100 m), robuste aux erreurs GEOS.
DROP TABLE IF EXISTS analyses.risque_polygones;
CREATE TABLE analyses.risque_polygones AS
SELECT classe, ST_Multi(ST_Subdivide(geom, 256))::geometry(MultiPolygon, 32629) AS geom
FROM (SELECT (dp).val::int AS classe, ST_Union(ST_MakeValid((dp).geom), 1.0) AS geom
      FROM (SELECT ST_DumpAsPolygons(rast) AS dp FROM analyses.risque) s
      GROUP BY 1) u;
CREATE INDEX risque_polygones_geom_gist ON analyses.risque_polygones USING GIST (geom);
ANALYZE analyses.risque_polygones;

SELECT classe, count(*) AS morceaux, round(sum(ST_Area(geom)) / 1e6) AS km2
FROM analyses.risque_polygones GROUP BY 1 ORDER BY 1;
