#!/usr/bin/env bash
# T4.2 · Régions et provinces des pays du bassin méditerranéen (Natural Earth admin-1) en CSV avec géométrie WKT,
# lisible par Spark : donnees/sedona/regions_med.csv (régénérable, non versionné).
source "$(dirname "$0")/lib/commun.sh"

ZIP=donnees/ne/ne_10m_admin_1_states_provinces.zip
[ -s "$ZIP" ] || erreur "$ZIP absent : scripts/telecharger_donnees.sh ne"
mkdir -p donnees/sedona
rm -f donnees/sedona/regions_med.csv   # le pilote CSV ne sait pas écraser un fichier existant (-overwrite)
gdal ogr2ogr -f CSV "$DONNEES/sedona/regions_med.csv" \
  "/vsizip/$DONNEES/ne/$(basename "$ZIP")/ne_10m_admin_1_states_provinces.shp" \
  -lco GEOMETRY=AS_WKT -select name,admin,adm0_a3 -where "adm0_a3 IN ($PAYS_MED_SQL)"
reussite "donnees/sedona/regions_med.csv : $(($(wc -l < donnees/sedona/regions_med.csv) - 1)) régions"
