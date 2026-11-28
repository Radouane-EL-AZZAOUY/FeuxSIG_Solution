#!/usr/bin/env bash
# F4 · Import des rasters préparés (scripts/preparer_raster.sh) avec raster2pgsql · It3 · B
# À 100 m, la zone fait moins d'un million de pixels : chaque raster reste en une seule tuile
# (ST_Slope n'a pas de bords internes). Le WorldCover à 10 m, plus lourd, est découpé en tuiles 100 × 100.
# Rejouable : -d supprime et recrée chaque table.
#   scripts/importer_raster.sh [dossier sous donnees/, défaut donnees/raster]
source "$(dirname "$0")/lib/commun.sh"
exiger_service db
SOURCE=${1:-donnees/raster}

vers_base() {   # vers_base <fichier sous $SOURCE> <table> [options raster2pgsql]
  local fichier=$1 table=$2; shift 2
  [ -s "$SOURCE/$fichier" ] || erreur "$SOURCE/$fichier absent : scripts/preparer_raster.sh"
  info "$fichier → $table"
  raster_vers_base "$SOURCE/$fichier" "$table" -s 32629 -d -I -C -M "$@"
}
vers_base mnt_100.tif        analyses.mnt
vers_base occupation_100.tif analyses.occupation
vers_base population_100.tif analyses.population
vers_base occupation_10m.tif analyses.occupation_10m -t 100x100

requete "SELECT r_table_name || ' : ' || num_bands || ' bande, ' || scale_x || ' m, SRID ' || srid
         FROM raster_columns WHERE r_table_schema = 'analyses' ORDER BY 1"
