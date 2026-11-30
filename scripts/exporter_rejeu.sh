#!/usr/bin/env bash
# F7 · Export d'une période passée de la zone en CSV, pour le mode rejeu du producteur · It5 · A
#   scripts/exporter_rejeu.sh                                  juillet 2022 → donnees/rejeu_2022_07.csv
#   scripts/exporter_rejeu.sh 2022-07-10 2022-07-16 donnees/rejeu_semaine.csv
# Le fichier est trié par date et heure, avec les colonnes FIRMS lues par le producteur.
source "$(dirname "$0")/lib/commun.sh"
debut=${1:-2022-07-01}
fin=${2:-2022-07-31}
fichier=${3:-donnees/rejeu_${debut:0:4}_${debut:5:2}.csv}
exiger_service db

REQUETE="SELECT DISTINCT f.latitude, f.longitude, f.acq_date, lpad(f.acq_time::text, 4, '0') AS acq_time,
                f.satellite, f.instrument, f.confidence, f.frp, f.daynight
         FROM brut.firms f, feuxsig.zone_etude z
         WHERE f.acq_date BETWEEN '$debut' AND '$fin'
           AND ST_Intersects(feuxsig.point_lonlat(f.longitude, f.latitude), z.geom)
         ORDER BY f.acq_date, acq_time"
mkdir -p "$(dirname "$fichier")"
copier_vers_csv "$REQUETE" > "$fichier"
reussite "$fichier : $(($(wc -l < "$fichier") - 1)) détection(s) du $debut au $fin"
