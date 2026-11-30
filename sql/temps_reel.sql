-- F7 · Alertes en temps réel : enregistrement idempotent d'une détection, vue des alertes actives · It5 · A et B
-- Le consommateur Kafka (kafka/consommateur.py) appelle feuxsig.enregistrer_detection, une transaction par message.

-- T5.5 : horodatage de production du message, pour mesurer la latence de la chaîne
ALTER TABLE feuxsig.alerte ADD COLUMN IF NOT EXISTS produit_le TIMESTAMPTZ;

-- T5.4 : une détection → un feu (s'il est nouveau et dans la zone) + une alerte par douar à moins de p_rayon_m.
-- Idempotent : si la détection existe déjà, ON CONFLICT n'insère rien et aucune alerte n'est créée ;
-- relire un message après un redémarrage ne double donc rien. Renvoie le nombre d'alertes créées.
CREATE OR REPLACE FUNCTION feuxsig.enregistrer_detection(
  p_date date, p_heure_hhmm int, p_satellite text, p_instrument text, p_confiance text, p_frp double precision,
  p_jour_nuit text, p_lat double precision, p_lon double precision, p_produit_le timestamptz,
  p_rayon_m double precision DEFAULT 2000)
RETURNS integer LANGUAGE sql AS $$
  WITH nouveau AS (
    INSERT INTO feuxsig.feu (date_acq, heure_acq, satellite, instrument, confiance, frp,
                             jour_nuit, lat_src, lon_src, geom)
    SELECT p_date, feuxsig.heure_firms(p_heure_hhmm), p_satellite, p_instrument, p_confiance, p_frp,
           p_jour_nuit, p_lat, p_lon, g.geom
    FROM (SELECT feuxsig.point_lonlat(p_lon, p_lat) AS geom) g
    WHERE ST_Intersects(g.geom, (SELECT geom FROM feuxsig.zone_etude))   -- même emprise que l'import de It1
    ON CONFLICT DO NOTHING
    RETURNING id_feu, date_acq, geom),
  alertes AS (
    INSERT INTO feuxsig.alerte (id_feu, date_acq, id_douar, distance_m, produit_le)
    SELECT n.id_feu, n.date_acq, d.id_douar, ST_Distance(d.geom, n.geom), p_produit_le
    FROM nouveau n JOIN feuxsig.douar d ON ST_DWithin(d.geom, n.geom, p_rayon_m)
    RETURNING 1)
  SELECT count(*)::int FROM alertes
$$;

-- T5.6 : alertes des dernières 24 h, avec ce qu'il faut pour décider (risque, secours, population)
CREATE OR REPLACE VIEW analyses.alertes_actives AS
SELECT a.id_feu, a.date_acq, a.date_alerte, round(a.distance_m) AS distance_m,
       d.id_douar, d.nom AS douar, e.classe_risque, e.population_500m,
       k.nom AS caserne, round(e.dist_caserne_m) AS dist_caserne_m, d.geom
FROM feuxsig.alerte a
JOIN feuxsig.douar d USING (id_douar)
LEFT JOIN analyses.douar_exposition e USING (id_douar)
LEFT JOIN feuxsig.caserne k ON k.id_caserne = e.id_caserne
WHERE a.date_alerte > now() - interval '24 hours';

-- T5.7 : latence de notre chaîne (message produit → alerte en base), médiane et 95e centile
CREATE OR REPLACE VIEW analyses.latence_alertes AS
SELECT count(*) AS alertes,
       percentile_cont(0.5)  WITHIN GROUP (ORDER BY date_alerte - produit_le) AS mediane,
       percentile_cont(0.95) WITHIN GROUP (ORDER BY date_alerte - produit_le) AS p95
FROM feuxsig.alerte WHERE produit_le IS NOT NULL;

-- T5.8 : alertes qu'un calcul en lot trouve et que le flux n'a pas produites (attendu : aucune)
CREATE OR REPLACE FUNCTION analyses.alertes_manquantes(p_debut date, p_fin date)
RETURNS TABLE (id_feu bigint, id_douar int) LANGUAGE sql STABLE AS $$
  SELECT f.id_feu, d.id_douar
  FROM feuxsig.feu f JOIN feuxsig.douar d ON ST_DWithin(d.geom, f.geom, 2000)
  WHERE f.date_acq BETWEEN p_debut AND p_fin
  EXCEPT
  SELECT a.id_feu, a.id_douar FROM feuxsig.alerte a WHERE a.date_acq BETWEEN p_debut AND p_fin
$$;

-- T5.7, T5.8 : bilan d'un essai de rejeu (scripts/tester_flux.sh), noté après chaque phase
CREATE TABLE IF NOT EXISTS analyses.essai_flux (
  id        SERIAL PRIMARY KEY,
  phase     TEXT NOT NULL,                 -- 'sans interruption' ou 'avec interruption'
  feux      BIGINT NOT NULL,
  alertes   BIGINT NOT NULL,
  mediane   INTERVAL,
  p95       INTERVAL,
  note_le   TIMESTAMPTZ NOT NULL DEFAULT now());

CREATE OR REPLACE FUNCTION analyses.noter_essai_flux(p_phase text, p_debut date, p_fin date)
RETURNS analyses.essai_flux LANGUAGE sql AS $$
  INSERT INTO analyses.essai_flux (phase, feux, alertes, mediane, p95)
  SELECT p_phase,
         (SELECT count(*) FROM feuxsig.feu WHERE date_acq BETWEEN p_debut AND p_fin),
         count(*),
         percentile_cont(0.5)  WITHIN GROUP (ORDER BY date_alerte - produit_le),
         percentile_cont(0.95) WITHIN GROUP (ORDER BY date_alerte - produit_le)
  FROM feuxsig.alerte WHERE date_acq BETWEEN p_debut AND p_fin
  RETURNING *
$$;

-- Avant chaque rejeu : retirer la période rejouée (les alertes d'abord, à cause de la clé étrangère)
CREATE OR REPLACE FUNCTION feuxsig.vider_periode(p_debut date, p_fin date)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE n bigint;
BEGIN
  DELETE FROM feuxsig.alerte WHERE date_acq BETWEEN p_debut AND p_fin;
  DELETE FROM feuxsig.feu    WHERE date_acq BETWEEN p_debut AND p_fin;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;
