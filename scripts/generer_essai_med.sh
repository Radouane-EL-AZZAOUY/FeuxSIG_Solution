#!/usr/bin/env bash
# Jeu d'essai de It4 : archive méditerranéenne synthétique, à la place de la demande FIRMS (plusieurs Go).
#   BASE=feuxsig_essai scripts/generer_essai_med.sh [nombre de points du bassin, défaut 1 000 000]
# donnees/essai/firms_med/zone.csv    détections distinctes de brut.firms (la zone d'étude : cohérence avec It3)
# donnees/essai/firms_med/bassin.csv  points aléatoires du bassin, tous hors de l'emprise de la zone
# donnees/essai/sedona/regions_med.csv  grille de régions de 3° en WKT, colonnes de Natural Earth
source "$(dirname "$0")/lib/commun.sh"
n=${1:-1000000}
D=donnees/essai
exiger_service db
mkdir -p "$D/firms_med" "$D/sedona"

COLONNES='latitude, longitude, bright_ti4, scan, track, acq_date, acq_time, satellite, instrument, confidence,
          version, bright_ti5, frp, daynight, type'
copier_vers_csv "SELECT DISTINCT $COLONNES FROM brut.firms" > "$D/firms_med/zone.csv"

copier_vers_csv "
  WITH emprise AS (SELECT ST_Transform(geom, 4326)::box2d AS b FROM feuxsig.zone_etude)
  SELECT round(lat::numeric, 5) AS latitude, round(lon::numeric, 5) AS longitude, 330.0 AS bright_ti4,
         0.4 AS scan, 0.4 AS track, make_date(2012 + (k % 14), 1 + (k % 12), 1 + (k % 28)) AS acq_date,
         (k % 24) * 100 + k % 60 AS acq_time, 'N' AS satellite, 'VIIRS' AS instrument, 'n' AS confidence,
         '2' AS version, 290.0 AS bright_ti5, round((random() * 40)::numeric, 1) AS frp, 'D' AS daynight, 0 AS type
  FROM (SELECT k, 30 + random() * 17 AS lat, -10 + random() * 47 AS lon FROM generate_series(1, $n) k) p, emprise
  WHERE NOT (lon BETWEEN ST_XMin(b) AND ST_XMax(b) AND lat BETWEEN ST_YMin(b) AND ST_YMax(b))" \
  > "$D/firms_med/bassin.csv"

copier_vers_csv "
  SELECT ST_AsText(ST_MakeEnvelope(x, y, x + 3, y + 3, 4326)) AS \"WKT\",
         format('Région %s %s', x, y) AS name, format('Pays %s', (x + 10) / 9) AS admin,
         format('P%s', (x + 10) / 9) AS adm0_a3
  FROM generate_series(-10, 36, 3) x, generate_series(30, 46, 3) y" > "$D/sedona/regions_med.csv"   # couvre tous les points

reussite "jeu d'essai It4 : $(($(wc -l < "$D/firms_med/zone.csv") + $(wc -l < "$D/firms_med/bassin.csv") - 2)) détections, $(($(wc -l < "$D/sedona/regions_med.csv") - 1)) régions"
