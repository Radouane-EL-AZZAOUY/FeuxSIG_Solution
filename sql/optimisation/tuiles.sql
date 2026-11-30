-- F6 · Tuiles vectorielles MVT publiées par pg_tileserv (profil web) · It6 · A
-- pg_tileserv publie toute fonction (z integer, x integer, y integer) RETURNS bytea :
-- https://access.crunchydata.com/documentation/pg_tileserv/1.0.9/usage/function-layers/
-- Les deux fonctions utilitaires portent la géométrie des tuiles une seule fois (DRY).

-- Emprise de la tuile dans le SRID des données : filtre && servi par les index GiST
CREATE OR REPLACE FUNCTION analyses.emprise_tuile(z integer, x integer, y integer)
RETURNS geometry LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT ST_Transform(ST_TileEnvelope(z, x, y), 32629)
$$;

-- Géométrie ramenée sur la grille de la tuile (4096 unités, marge de 64) ; pas de simplification à part
CREATE OR REPLACE FUNCTION analyses.geom_tuile(g geometry, z integer, x integer, y integer)
RETURNS geometry LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT ST_AsMVTGeom(ST_Transform(g, 3857), ST_TileEnvelope(z, x, y), 4096, 64, true)
$$;

CREATE OR REPLACE FUNCTION analyses.tuile_risque(z integer, x integer, y integer)
RETURNS bytea LANGUAGE sql STABLE PARALLEL SAFE AS $$
  SELECT ST_AsMVT(t, 'analyses.tuile_risque', 4096, 'geom')
  FROM (SELECT r.classe, analyses.geom_tuile(r.geom, z, x, y) AS geom
        FROM analyses.risque_polygones r
        WHERE r.geom && analyses.emprise_tuile(z, x, y)) AS t
$$;
COMMENT ON FUNCTION analyses.tuile_risque IS 'Carte de risque : classes 1 (faible) à 4 (critique)';

CREATE OR REPLACE FUNCTION analyses.tuile_douars(z integer, x integer, y integer)
RETURNS bytea LANGUAGE sql STABLE PARALLEL SAFE AS $$
  SELECT ST_AsMVT(t, 'analyses.tuile_douars', 4096, 'geom')
  FROM (SELECT d.id_douar, d.nom, e.classe_risque, round(e.dist_caserne_m) AS dist_caserne_m,
               e.population_500m, analyses.geom_tuile(d.geom, z, x, y) AS geom
        FROM feuxsig.douar d JOIN analyses.douar_exposition e USING (id_douar)
        WHERE d.geom && analyses.emprise_tuile(z, x, y)) AS t
$$;
COMMENT ON FUNCTION analyses.tuile_douars IS 'Douars : classe de risque, distance à la caserne, population à 500 m';

CREATE OR REPLACE FUNCTION analyses.tuile_alertes(z integer, x integer, y integer)
RETURNS bytea LANGUAGE sql STABLE PARALLEL SAFE AS $$
  SELECT ST_AsMVT(t, 'analyses.tuile_alertes', 4096, 'geom')
  FROM (SELECT a.douar, a.distance_m, a.classe_risque, a.caserne, a.date_alerte::text AS date_alerte,
               analyses.geom_tuile(a.geom, z, x, y) AS geom
        FROM analyses.alertes_actives a
        WHERE a.geom && analyses.emprise_tuile(z, x, y)) AS t
$$;
COMMENT ON FUNCTION analyses.tuile_alertes IS 'Alertes des dernières 24 h (vue analyses.alertes_actives)';

-- Tuile repère pour les contrôles : le centre de la province au niveau de zoom z
CREATE OR REPLACE FUNCTION analyses.tuile_centre(z integer DEFAULT 10, OUT z_ integer, OUT x integer, OUT y integer)
LANGUAGE sql STABLE AS $$
  SELECT z, floor((ST_X(c) + 180) / 360 * 2 ^ z)::int,
         floor((1 - ln(tan(radians(ST_Y(c))) + 1 / cos(radians(ST_Y(c)))) / pi()) / 2 * 2 ^ z)::int
  FROM (SELECT ST_Transform(ST_PointOnSurface(geom), 4326) AS c FROM feuxsig.province) p
$$;

SELECT z_ AS z, x, y, length(analyses.tuile_risque(z_, x, y)) AS octets_risque,
       length(analyses.tuile_douars(z_, x, y)) AS octets_douars
FROM analyses.tuile_centre();
