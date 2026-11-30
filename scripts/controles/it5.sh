#!/usr/bin/env bash
# It5 · Temps réel avec Kafka — critères d'acceptation (chargé par scripts/verifier.sh)
# Préalable : scripts/tester_flux.sh (rejeu de juillet 2022 sans puis avec interruption du consommateur).
# Restent manuels : mode API pendant 1 heure, rafraîchissement de la couche QGIS.

ESSAI="SELECT * FROM analyses.essai_flux WHERE phase = '%s' ORDER BY id DESC LIMIT 1"
printf -v SANS "$ESSAI" 'sans interruption'
printf -v AVEC "$ESSAI" 'avec interruption'

section 'It5 · Temps réel avec Kafka'
controle_valeur 'Exhaustivité : le flux a produit toutes les alertes du calcul en lot (juillet 2022)' 0 \
  "SELECT count(*) FROM analyses.alertes_manquantes('2022-07-01', '2022-07-31')"
controle_vrai   'Idempotence : avec interruption, mêmes feux et mêmes alertes que sans interruption' \
  "SELECT s.feux = a.feux AND s.alertes = a.alertes AND a.id > s.id FROM ($SANS) s, ($AVEC) a"
controle_vrai   'Doublons : un feu par détection distincte rejouée' \
  "SELECT (SELECT count(*) FROM feuxsig.feu WHERE date_acq BETWEEN '2022-07-01' AND '2022-07-31')
        = (SELECT count(*) FROM (SELECT DISTINCT acq_date, acq_time, satellite, latitude, longitude
                                 FROM brut.firms f, feuxsig.zone_etude z
                                 WHERE acq_date BETWEEN '2022-07-01' AND '2022-07-31'
                                   AND ST_Intersects(feuxsig.point_lonlat(longitude, latitude), z.geom)) s)"
controle_vrai   'Latence : 95e centile sous 5 minutes (rejeu sans interruption)' \
  "SELECT alertes > 0 AND p95 < interval '5 minutes' FROM ($SANS) s"
afficher        'phases du dernier essai (feux · alertes · médiane · 95e centile)' \
  "SELECT string_agg(phase || ' : ' || feux || ' · ' || alertes || ' · ' || mediane || ' · ' || p95, '  |  ' ORDER BY id)
   FROM (($SANS) UNION ALL ($AVEC)) e"
controle_vrai   'Vue des alertes actives disponible' \
  "SELECT count(*) >= 0 FROM analyses.alertes_actives"
