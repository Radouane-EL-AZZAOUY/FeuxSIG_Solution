#!/usr/bin/env bash
# F4 · Préparation des rasters sur une grille commune avec gdalwarp · It3 · B
# Toutes les couches à 100 m sortent de la même commande : 32629, alignée sur les multiples de la résolution
# (-tap), découpée à la zone d'étude. C'est ce qui permet à ST_MapAlgebra de les combiner pixel à pixel.
# Entrées (scripts/telecharger_donnees.sh raster) : <dossier>/dem/*.tif, worldcover/*.tif, worldpop.tif
#   scripts/preparer_raster.sh [dossier sous donnees/, défaut donnees/raster]
source "$(dirname "$0")/lib/commun.sh"
exiger_service db

SOURCE=${1:-donnees/raster}
R=$DONNEES/${SOURCE#donnees/}
for motif in 'dem/*.tif' 'worldcover/*.tif' 'worldpop.tif'; do
  compgen -G "$SOURCE/$motif" > /dev/null || erreur "$SOURCE/$motif absent : scripts/telecharger_donnees.sh raster"
done

info 'zone d étude → GeoPackage (découpe)'
gdal ogr2ogr -f GPKG -overwrite "$R/zone_etude.gpkg" "$(connexion_ogr)" -sql 'SELECT geom FROM feuxsig.zone_etude' -nln zone_etude

info 'assemblage des tuiles'
gdal sh -c "gdalbuildvrt -overwrite $R/dem.vrt $R/dem/*.tif && gdalbuildvrt -overwrite $R/worldcover.vrt $R/worldcover/*.tif"

# Options communes à toutes les couches (DRY) ; seuls la résolution, le rééchantillonnage et le type changent
GRILLE=(-overwrite -t_srs EPSG:32629 -tap -cutline "$R/zone_etude.gpkg" -crop_to_cutline -co COMPRESS=DEFLATE)
vers_grille() {   # vers_grille <résolution> <rééchantillonnage> <type> <nodata> <entrée> <sortie>
  info "→ $(basename "$6") ($1 m, $2)"
  gdal gdalwarp "${GRILLE[@]}" -tr "$1" "$1" -r "$2" -ot "$3" -dstnodata "$4" "$5" "$6"
}
vers_grille 100 bilinear Float32 -9999 "$R/dem.vrt"        "$R/mnt_100.tif"         # relief : bilinéaire
vers_grille 100 mode     Byte    0     "$R/worldcover.vrt" "$R/occupation_100.tif"  # classes : majoritaire
vers_grille 100 sum      Float32 -1    "$R/worldpop.tif"   "$R/population_100.tif"  # population : somme (GDAL ≥ 3.1)
vers_grille 10  near     Byte    0     "$R/worldcover.vrt" "$R/occupation_10m.tif"  # comparaison OSM (T3.10)

# Contrôle : la somme conserve la population (à comparer avec le total WorldPop de la zone)
gdal gdalinfo -stats -nomd "$R/population_100.tif" | grep -E 'Size is|STATISTICS_MEAN|Pixel Size' || true
reussite "rasters préparés dans $SOURCE"
