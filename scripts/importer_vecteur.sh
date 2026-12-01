#!/usr/bin/env bash
# F1 · Import des couches OSM dans le schéma brut avec ogr2ogr · It1 · B
# Les shapefiles sont lus directement dans le zip Geofabrik (/vsizip/) : rien à décompresser.
# Rejouable : -overwrite remplace chaque table brute.
source "$(dirname "$0")/lib/commun.sh"
exiger_service db

ZIP=donnees/osm/morocco-latest-free.shp.zip
PBF=donnees/osm/morocco-latest.osm.pbf
for f in "$ZIP" "$PBF"; do
  [ -s "$f" ] || erreur "$f absent : scripts/telecharger_donnees.sh osm"
done

vers_brut() {   # vers_brut <table> <options ogr2ogr…> <source> [couche]
  local table=$1; shift
  info "→ brut.$table"
  gdal ogr2ogr -f PostgreSQL "$(connexion_ogr)" -overwrite -nln "brut.$table" \
    -lco GEOMETRY_NAME=geom -gt 65536 "$@"
}

SHP=/vsizip/$DONNEES/osm/$(basename "$ZIP")
# Un zip tronqué n'a pas de répertoire central : GDAL n'y voit aucune couche
gdal ogrinfo -ro -so -q "$SHP/gis_osm_landuse_a_free_1.shp" > /dev/null 2>&1 ||
  erreur "$ZIP illisible (téléchargement incomplet ?) : scripts/telecharger_donnees.sh osm le vérifie et le complète"

vers_brut osm_landuse   -nlt PROMOTE_TO_MULTI "$SHP/gis_osm_landuse_a_free_1.shp"
vers_brut osm_water     -nlt PROMOTE_TO_MULTI "$SHP/gis_osm_water_a_free_1.shp"
vers_brut osm_pois_surf -nlt PROMOTE_TO_MULTI "$SHP/gis_osm_pois_a_free_1.shp"
vers_brut osm_roads     -nlt PROMOTE_TO_MULTI "$SHP/gis_osm_roads_free_1.shp"
vers_brut osm_places                          "$SHP/gis_osm_places_free_1.shp"
vers_brut osm_pois                            "$SHP/gis_osm_pois_free_1.shp"

# Limites administratives : provinces (niveau 5) et communes (niveau 8), seule couche lue dans le .pbf
vers_brut osm_limites -nlt PROMOTE_TO_MULTI \
  -where "boundary = 'administrative' AND admin_level IN ('5', '8')" \
  "$DONNEES/osm/$(basename "$PBF")" multipolygons

# Avant de fixer les filtres de 02_transformer.sql : quelles classes existent vraiment ?
psql_db -c "SELECT 'landuse' AS couche, fclass, count(*) FROM brut.osm_landuse GROUP BY fclass
            UNION ALL SELECT 'places', fclass, count(*) FROM brut.osm_places GROUP BY fclass
            UNION ALL SELECT 'water', fclass, count(*) FROM brut.osm_water GROUP BY fclass
            ORDER BY 1, 3 DESC"
reussite "couches OSM importées dans brut"
