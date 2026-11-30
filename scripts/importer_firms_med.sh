#!/usr/bin/env bash
# T4.9 · Les mêmes données que Sedona dans PostGIS (brut.firms_med, brut.regions_med), pour comparer les temps.
#   scripts/importer_firms_med.sh                 donnees/firms_med/*.csv et Natural Earth
#   scripts/importer_firms_med.sh donnees/essai   jeu d'essai (firms_med/*.csv et sedona/regions_med.csv)
source "$(dirname "$0")/lib/commun.sh"
dossier=${1:-donnees}
exiger_service db

shopt -s nullglob
fichiers=("$dossier"/firms_med/*.csv)
[ ${#fichiers[@]} -gt 0 ] || erreur "aucun CSV dans $dossier/firms_med : scripts/telecharger_donnees.sh firms_med"

requete 'DROP TABLE IF EXISTS brut.firms_med; CREATE TABLE brut.firms_med (LIKE brut.firms)' > /dev/null
for f in "${fichiers[@]}"; do
  importer_csv brut.firms_med "$f"
done

# Régions : depuis le CSV WKT déjà préparé pour Spark (mêmes polygones des deux côtés)
gdal ogr2ogr -f PostgreSQL "$(connexion_ogr)" -overwrite -nln brut.regions_med -nlt PROMOTE_TO_MULTI \
  -lco GEOMETRY_NAME=geom -a_srs EPSG:4326 -oo GEOM_POSSIBLE_NAMES=WKT -oo KEEP_GEOM_COLUMNS=NO \
  "$DONNEES/${dossier#donnees}/sedona/regions_med.csv"
requete "SELECT (SELECT count(*) FROM brut.firms_med) || ' détections, ' || (SELECT count(*) FROM brut.regions_med) || ' régions'"
