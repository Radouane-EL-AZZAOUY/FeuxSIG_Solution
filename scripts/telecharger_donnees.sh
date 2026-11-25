#!/usr/bin/env bash
# Téléchargement des données publiques ; chaque fichier est tracé dans donnees/SOURCES.md.
#   scripts/telecharger_donnees.sh osm firms     (It1)
# Un fichier déjà présent n'est pas retéléchargé ; un téléchargement interrompu reprend.
# Chaque jeu est une fonction jeu_<nom> : ajouter un jeu ne modifie pas les autres.
source "$(dirname "$0")/lib/commun.sh"

readonly LICENCE_OSM='ODbL 1.0, © contributeurs OpenStreetMap'
readonly LICENCE_FIRMS='Libre, citer NASA LANCE FIRMS'

telecharger() {   # telecharger <url> <fichier sous donnees/> <licence> [remarque]
  local url=$1 cible=$2 licence=$3 remarque=${4:-}
  if [ -s "$cible" ]; then info "déjà présent : $cible"; return; fi
  mkdir -p "$(dirname "$cible")"
  info "$url"
  curl -fL --retry 3 --retry-delay 5 -C - -o "$cible.partiel" "$url"
  mv "$cible.partiel" "$cible"
  printf '| `%s` | <%s> | %s | %s | %s |\n' "${cible#donnees/}" "$url" "$(date +%F)" "$licence" "$remarque" \
    >> donnees/SOURCES.md
}

# --- It1 : extrait OpenStreetMap du Maroc (Geofabrik), couches thématiques et limites administratives
jeu_osm() {
  local base=https://download.geofabrik.de/africa
  telecharger "$base/morocco-latest-free.shp.zip" donnees/osm/morocco-latest-free.shp.zip "$LICENCE_OSM" \
    'shapefiles « free » : occupation du sol, eau, lieux, routes, POI'
  telecharger "$base/morocco-latest.osm.pbf" donnees/osm/morocco-latest.osm.pbf "$LICENCE_OSM" \
    'limites administratives (niveaux 5 et 8)'
}

# --- It1 : détections VIIRS S-NPP du Maroc, un CSV par année (données scientifiques définitives)
jeu_firms() {
  local annee
  for annee in $(seq 2012 2025); do
    telecharger "https://firms.modaps.eosdis.nasa.gov/data/country/viirs-snpp/$annee/viirs-snpp_${annee}_Morocco.csv" \
      "donnees/firms/viirs-snpp_${annee}_Morocco.csv" "$LICENCE_FIRMS" "VIIRS S-NPP, Maroc, $annee"
  done
}

[ $# -gt 0 ] || erreur "jeux disponibles : $(declare -F | sed -n 's/^declare -f jeu_//p' | tr '\n' ' ')"
for jeu in "$@"; do
  declare -F "jeu_$jeu" > /dev/null || erreur "jeu inconnu : $jeu"
  "jeu_$jeu"
done
reussite "téléchargements terminés : $*"
