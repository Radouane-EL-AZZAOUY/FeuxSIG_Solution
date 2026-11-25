-- F1 F2 · Transformation brut → feuxsig : zone d'étude, reprojection, validité, filtres, rattachements · It1 · B, relu par A
-- Seul passage de la couche brut à la couche feuxsig. En cas d'erreur, on corrige ce script et on le relance :
-- les tables brutes ne sont jamais modifiées.
--
-- Paramètre : :'province' (PROVINCE du .env, fourni par scripts/lib/commun.sh).
-- Exécution en une seule transaction : une erreur n'a aucun effet.
-- Rejouable : le référentiel (province … plan_eau) est vidé puis reconstruit dans un ordre stable, donc avec les
-- mêmes identifiants ; vider le référentiel vide aussi feuxsig.alerte, qui pointe vers les douars.
-- Les feux, eux, sont ajoutés avec ON CONFLICT DO NOTHING : relancer ne crée aucun doublon.

-- Province rendue lisible dans les blocs DO (\gset : sans affichage)
SELECT set_config('feuxsig.province', :'province', true) AS province_courante \gset

TRUNCATE feuxsig.province, feuxsig.zone_etude, feuxsig.commune, feuxsig.douar, feuxsig.foret,
         feuxsig.route, feuxsig.caserne, feuxsig.plan_eau RESTART IDENTITY CASCADE;

-- 1. Province étudiée (niveau administratif 5), reconnue par son nom OSM ou son nom français
INSERT INTO feuxsig.province (nom, osm_id, geom)
SELECT coalesce(feuxsig.balise_osm(other_tags, 'name:fr'), name), coalesce(osm_id, osm_way_id), feuxsig.en_surface(geom)
FROM brut.osm_limites
WHERE admin_level = '5'
  AND (name ILIKE '%' || :'province' || '%'
       OR feuxsig.balise_osm(other_tags, 'name:fr') ILIKE '%' || :'province' || '%');

DO $$
DECLARE n int := (SELECT count(*) FROM feuxsig.province);
BEGIN
  IF n <> 1 THEN
    RAISE EXCEPTION 'province « % » : % limite(s) OSM de niveau 5 trouvée(s), 1 attendue', current_setting('feuxsig.province'), n
      USING HINT = 'Candidats : SELECT name, osm_id FROM brut.osm_limites WHERE admin_level = ''5'' ORDER BY name; puis corriger PROVINCE dans .env';
  END IF;
END $$;

-- 2. Zone d'étude : province + 10 km (les feux et les secours ne s'arrêtent pas à la limite)
INSERT INTO feuxsig.zone_etude (marge_m, geom)
SELECT 10000, ST_Multi(ST_Buffer(geom, 10000)) FROM feuxsig.province;

-- La même zone en degrés, le temps du script, pour filtrer les tables brutes (4326) avec leur index GiST
CREATE TEMP TABLE zone_4326 ON COMMIT DROP AS SELECT ST_Transform(geom, 4326) AS geom FROM feuxsig.zone_etude;

-- 3. Communes (niveau 8) de la zone ; population lue dans les balises OSM ; province calculée une fois
INSERT INTO feuxsig.commune (nom, osm_id, population_2014, id_province, geom)
SELECT coalesce(feuxsig.balise_osm(l.other_tags, 'name:fr'), l.name, coalesce(l.osm_id, l.osm_way_id)),
       coalesce(l.osm_id, l.osm_way_id),
       NULLIF(regexp_replace(feuxsig.balise_osm(l.other_tags, 'population'), '\D', '', 'g'), '')::int,
       p.id_province,
       s.geom
FROM brut.osm_limites l
JOIN zone_4326 z ON ST_Intersects(l.geom, z.geom)
CROSS JOIN LATERAL (SELECT feuxsig.en_surface(l.geom) AS geom) s
LEFT JOIN feuxsig.province p ON ST_Within(ST_PointOnSurface(s.geom), p.geom)
WHERE l.admin_level = '8' AND NOT ST_IsEmpty(s.geom)
ORDER BY coalesce(l.osm_id, l.osm_way_id);

-- 4. Forêts et maquis (classes Geofabrik : forest regroupe landuse=forest et natural=wood)
INSERT INTO feuxsig.foret (osm_id, nom, type_vegetation, geom)
SELECT o.osm_id, o.name, o.fclass, s.geom
FROM brut.osm_landuse o
JOIN zone_4326 z ON ST_Intersects(o.geom, z.geom)
CROSS JOIN LATERAL (SELECT feuxsig.en_surface(o.geom) AS geom) s
WHERE o.fclass IN ('forest', 'scrub', 'heath') AND NOT ST_IsEmpty(s.geom)
ORDER BY o.osm_id;

-- 5. Douars ; la commune est calculée une fois par ST_Within puis stockée en clé étrangère
--    (LIMIT 1 : un point posé sur une limite commune ne crée pas de doublon)
INSERT INTO feuxsig.douar (osm_id, nom, type_lieu, id_commune, geom)
SELECT p.osm_id, p.name, p.fclass, c.id_commune, g.geom
FROM brut.osm_places p
JOIN zone_4326 z ON ST_Intersects(p.geom, z.geom)
CROSS JOIN LATERAL (SELECT feuxsig.en_point(p.geom) AS geom) g
LEFT JOIN LATERAL (SELECT id_commune FROM feuxsig.commune c
                   WHERE ST_Within(g.geom, c.geom) ORDER BY id_commune LIMIT 1) c ON true
WHERE p.fclass IN ('village', 'hamlet', 'locality', 'isolated_dwelling')
ORDER BY p.osm_id;

-- 6. Routes
INSERT INTO feuxsig.route (osm_id, nom, type_route, geom)
SELECT r.osm_id, r.name, r.fclass, s.geom
FROM brut.osm_roads r
JOIN zone_4326 z ON ST_Intersects(r.geom, z.geom)
CROSS JOIN LATERAL (SELECT feuxsig.en_lignes(r.geom) AS geom) s
WHERE NOT ST_IsEmpty(s.geom)
ORDER BY r.osm_id;

-- 7. Casernes : OSM (points et bâtiments) puis complément manuel ; même filtre de zone pour les trois
INSERT INTO feuxsig.caserne (nom, source, reference, geom)
SELECT c.nom, c.source, c.reference, c.geom
FROM (SELECT name AS nom, 'osm' AS source, 'osm:' || osm_id AS reference, feuxsig.en_point(geom) AS geom
      FROM brut.osm_pois WHERE fclass = 'fire_station'
      UNION ALL
      SELECT name, 'osm', 'osm:' || osm_id, feuxsig.en_point(geom)
      FROM brut.osm_pois_surf WHERE fclass = 'fire_station'
      UNION ALL
      SELECT nom, 'manuel', source, feuxsig.point_lonlat(longitude, latitude)
      FROM brut.casernes_complement) c
WHERE ST_Intersects(c.geom, (SELECT geom FROM feuxsig.zone_etude))
ORDER BY c.source, c.reference;

-- 8. Plans d'eau d'au moins 1 ha
INSERT INTO feuxsig.plan_eau (osm_id, nom, type, surface_m2, geom)
SELECT o.osm_id, o.name, o.fclass, ST_Area(s.geom), s.geom
FROM brut.osm_water o
JOIN zone_4326 z ON ST_Intersects(o.geom, z.geom)
CROSS JOIN LATERAL (SELECT feuxsig.en_surface(o.geom) AS geom) s
WHERE o.fclass IN ('reservoir', 'water') AND ST_Area(s.geom) >= 10000
ORDER BY o.osm_id;

-- 9. Feux : détections de la zone, reprojetées ; ON CONFLICT ignore les doublons (import rejouable).
--    Fonction à part pour pouvoir relancer cette seule étape (contrôle « Doublons » de It1).
CREATE OR REPLACE FUNCTION feuxsig.charger_feux() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE ajoutes bigint;
BEGIN
  INSERT INTO feuxsig.feu (date_acq, heure_acq, satellite, instrument, confiance, frp,
                           jour_nuit, lat_src, lon_src, geom)
  SELECT f.acq_date, feuxsig.heure_firms(f.acq_time), f.satellite, f.instrument, f.confidence, f.frp,
         f.daynight, f.latitude, f.longitude, p.geom
  FROM brut.firms f
  CROSS JOIN LATERAL (SELECT feuxsig.point_lonlat(f.longitude, f.latitude) AS geom) p
  WHERE ST_Intersects(p.geom, (SELECT geom FROM feuxsig.zone_etude))
  ORDER BY f.acq_date, f.acq_time
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS ajoutes = ROW_COUNT;
  RETURN ajoutes;
END $$;

SELECT feuxsig.charger_feux() AS feux_ajoutes;

ANALYZE feuxsig.province, feuxsig.zone_etude, feuxsig.commune, feuxsig.douar, feuxsig.foret,
        feuxsig.route, feuxsig.caserne, feuxsig.plan_eau, feuxsig.feu;

-- Bilan
SELECT 'province' AS table_nom, count(*) AS lignes FROM feuxsig.province
UNION ALL SELECT 'commune',  count(*) FROM feuxsig.commune
UNION ALL SELECT 'douar',    count(*) FROM feuxsig.douar
UNION ALL SELECT 'foret',    count(*) FROM feuxsig.foret
UNION ALL SELECT 'route',    count(*) FROM feuxsig.route
UNION ALL SELECT 'caserne',  count(*) FROM feuxsig.caserne
UNION ALL SELECT 'plan_eau', count(*) FROM feuxsig.plan_eau
UNION ALL SELECT 'feu',      count(*) FROM feuxsig.feu;
