-- F5 · Douars exposés, version 1 : distances à la forêt, à la caserne, au plan d'eau et à la route les plus proches · It2 · A
-- Quatre recherches KNN (<->) par douar, servies par les index GiST.
-- LEFT JOIN LATERAL : un douar reste dans la table même si une couche est vide (distance NULL, signalée par le contrôle).
-- La table est vidée puis remplie (et non supprimée) : les colonnes ajoutées en It3 et les vues de It3 à It6 restent.

CREATE TABLE IF NOT EXISTS analyses.douar_exposition (
  id_douar       INT PRIMARY KEY REFERENCES feuxsig.douar,
  nom            TEXT,
  dist_foret_m   REAL,
  id_caserne     INT,
  dist_caserne_m REAL,
  id_plan_eau    INT,
  dist_eau_m     REAL,
  dist_route_m   REAL);
TRUNCATE analyses.douar_exposition;

INSERT INTO analyses.douar_exposition (id_douar, nom, dist_foret_m, id_caserne, dist_caserne_m,
                                      id_plan_eau, dist_eau_m, dist_route_m)
SELECT d.id_douar, d.nom, fo.dist_m, c.id_caserne, c.dist_m, e.id_plan_eau, e.dist_m, r.dist_m
FROM feuxsig.douar d
LEFT JOIN LATERAL (SELECT ST_Distance(d.geom, x.geom) AS dist_m FROM feuxsig.foret x
                   ORDER BY x.geom <-> d.geom LIMIT 1) fo ON true
LEFT JOIN LATERAL (SELECT x.id_caserne, ST_Distance(d.geom, x.geom) AS dist_m FROM feuxsig.caserne x
                   ORDER BY x.geom <-> d.geom LIMIT 1) c ON true
LEFT JOIN LATERAL (SELECT x.id_plan_eau, ST_Distance(d.geom, x.geom) AS dist_m FROM feuxsig.plan_eau x
                   ORDER BY x.geom <-> d.geom LIMIT 1) e ON true
LEFT JOIN LATERAL (SELECT ST_Distance(d.geom, x.geom) AS dist_m FROM feuxsig.route x
                   ORDER BY x.geom <-> d.geom LIMIT 1) r ON true;
ANALYZE analyses.douar_exposition;

-- Douars avec leur géométrie, pour QGIS (carte des distances à la caserne, T2.8) et le web.
-- La géométrie vient en premier : les colonnes ajoutées en It3 s'ajoutent à la fin sans casser la vue.
CREATE OR REPLACE VIEW analyses.douars_carte AS
SELECT d.geom, e.* FROM analyses.douar_exposition e JOIN feuxsig.douar d USING (id_douar);

SELECT count(*) AS douars, round(avg(dist_foret_m)) AS foret_moy_m, round(avg(dist_caserne_m)) AS caserne_moy_m,
       round(max(dist_caserne_m)) AS caserne_max_m
FROM analyses.douar_exposition;
