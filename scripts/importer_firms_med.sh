#!/usr/bin/env bash
# T4.9 · Les mêmes données que Sedona dans PostGIS (brut.firms_med, brut.regions_med), pour comparer les temps.
#   scripts/importer_firms_med.sh                 donnees/firms_med/*.csv et Natural Earth
#   scripts/importer_firms_med.sh donnees/essai   jeu d'essai (firms_med/*.csv et sedona/regions_med.csv)
source "$(dirname "$0")/lib/commun.sh"
dossier=${1:-donnees}
exiger_base

shopt -s nullglob
fichiers=("$dossier"/firms_med/*.csv)
[ ${#fichiers[@]} -gt 0 ] || erreur "aucun CSV dans $dossier/firms_med : scripts/telecharger_donnees.sh firms_med"

# Géométrie calculée au chargement (colonne générée) et non par un UPDATE ensuite : un UPDATE de 6,9 millions de lignes
# suivi de CREATE INDEX dans la même transaction (bigdata/postgis_comparaison.sql) rend l'index inutilisable jusqu'à la
# fin de la transaction (indcheckxmin), et S1 était alors mesurée sans l'index des points (62,8 s au lieu de 20 s).
requete 'DROP TABLE IF EXISTS brut.firms_med;
         CREATE TABLE brut.firms_med (LIKE brut.firms,
           geom geometry(Point, 4326) GENERATED ALWAYS AS (ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)) STORED)' > /dev/null
for f in "${fichiers[@]}"; do
  importer_csv brut.firms_med "$f"
done
requete 'VACUUM (ANALYZE) brut.firms_med'   # après un chargement en masse : statistiques et carte de visibilité à jour

# Régions : depuis le CSV WKT déjà préparé pour Spark (mêmes polygones des deux côtés)
gdal ogr2ogr -f PostgreSQL "$(connexion_ogr)" -overwrite -nln brut.regions_med -nlt PROMOTE_TO_MULTI \
  -lco GEOMETRY_NAME=geom -a_srs EPSG:4326 -oo GEOM_POSSIBLE_NAMES=WKT -oo KEEP_GEOM_COLUMNS=NO \
  "$DONNEES/${dossier#donnees}/sedona/regions_med.csv"
requete "SELECT (SELECT count(*) FROM brut.firms_med) || ' détections, ' || (SELECT count(*) FROM brut.regions_med) || ' régions'"
