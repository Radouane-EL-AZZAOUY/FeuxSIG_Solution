#!/usr/bin/env bash
# Téléchargement des données publiques ; chaque fichier est tracé dans donnees/SOURCES.md.
#   scripts/telecharger_donnees.sh osm firms     (It1)
# Un fichier déjà présent n'est pas retéléchargé ; un téléchargement interrompu reprend.
# Chaque jeu est une fonction jeu_<nom> : ajouter un jeu ne modifie pas les autres.
source "$(dirname "$0")/lib/commun.sh"

readonly LICENCE_OSM='ODbL 1.0, © contributeurs OpenStreetMap'
readonly LICENCE_FIRMS='Libre, citer NASA LANCE FIRMS'

# --- Intégrité : un fichier n'est « présent » que s'il est complet. Taille comparée à celle annoncée par le
# serveur ; somme MD5 en plus quand la source en publie une (Geofabrik : .osm.pbf.md5).
entete() {   # entete <url> <nom> : valeur du dernier en-tête <nom> après redirections ; vide si injoignable
  { curl -sIL --max-time 30 "$1" || true; } | tr -d '\r' |
    awk -v nom="$(tr '[:upper:]' '[:lower:]' <<< "$2"):" 'tolower($1) == nom { $1 = ""; v = substr($0, 2) } END { print v }'
}
fichier_complet() {   # fichier_complet <fichier> <url> [url du MD5]
  local fichier=$1 url=$2 url_md5=${3:-} attendu
  attendu=$(entete "$url" Content-Length)
  if [ -z "$attendu" ]; then avertir "taille annoncée inconnue (hors ligne ?) : $fichier non vérifié"; return 0; fi
  [ "$(stat -c %s "$fichier")" = "$attendu" ] || return 1
  [ -n "$url_md5" ] || return 0
  attendu=$({ curl -fsL --max-time 60 "$url_md5" || true; } | cut -d ' ' -f 1)
  [ -z "$attendu" ] || [ "$(md5sum "$fichier" | cut -d ' ' -f 1)" = "$attendu" ]
}
morceau_reprenable() {   # un morceau ne se complète que s'il date de la version en ligne (fichiers « latest »)
  local morceau=$1 url=$2 publie
  publie=$(entete "$url" Last-Modified)
  [ -z "$publie" ] || [ "$(stat -c %Y "$morceau")" -ge "$(date -d "$publie" +%s)" ]
}

telecharger() {   # telecharger <url> <fichier sous donnees/> <licence> [remarque] [url du MD5]
  local url=$1 cible=$2 licence=$3 remarque=${4:-} url_md5=${5:-}
  if [ -s "$cible" ]; then
    if fichier_complet "$cible" "$url" "$url_md5"; then info "déjà présent, complet : $cible"; return; fi
    avertir "$cible incomplet, corrompu ou périmé ($(du -h "$cible" | cut -f 1)) : nouveau téléchargement"
    mv "$cible" "$cible.partiel"
  fi
  if [ -s "$cible.partiel" ] && ! morceau_reprenable "$cible.partiel" "$url"; then
    avertir "le morceau déjà téléchargé date d'une version antérieure : on repart de zéro"
    rm -f "$cible.partiel"
  fi
  mkdir -p "$(dirname "$cible")"
  info "$url"
  curl -fL --retry 5 --retry-delay 5 -C - -o "$cible.partiel" "$url" || true   # reprise si un morceau existe
  if ! fichier_complet "$cible.partiel" "$url" "$url_md5"; then
    # morceau d'une version antérieure (fichier « latest » mis à jour entre-temps) : on repart de zéro, une fois
    avertir "contrôle échoué après reprise : téléchargement complet de $cible"
    rm -f "$cible.partiel"
    curl -fL --retry 5 --retry-delay 5 -o "$cible.partiel" "$url"
    fichier_complet "$cible.partiel" "$url" "$url_md5" || erreur "$cible : téléchargement incomplet ou corrompu"
  fi
  mv "$cible.partiel" "$cible"
  grep -qF "\`${cible#donnees/}\`" donnees/SOURCES.md ||   # une ligne par fichier, même après un nouveau téléchargement
    printf '| `%s` | <%s> | %s | %s | %s |\n' "${cible#donnees/}" "$url" "$(date +%F)" "$licence" "$remarque" \
      >> donnees/SOURCES.md
}

# --- It1 : extrait OpenStreetMap du Maroc (Geofabrik), couches thématiques et limites administratives
jeu_osm() {   # Geofabrik ne publie de somme MD5 que pour le .pbf ; le zip est contrôlé par sa taille
  local base=https://download.geofabrik.de/africa/morocco
  telecharger "$base/morocco-latest-free.shp.zip" donnees/osm/morocco-latest-free.shp.zip "$LICENCE_OSM" \
    'shapefiles « free » : occupation du sol, eau, lieux, routes, POI'
  telecharger "$base/morocco-latest.osm.pbf" donnees/osm/morocco-latest.osm.pbf "$LICENCE_OSM" \
    'limites administratives (niveaux 5 et 8)' "$base/morocco-latest.osm.pbf.md5"
}

# --- It1 : détections VIIRS S-NPP du Maroc, un CSV par année (données scientifiques définitives)
jeu_firms() {
  local annee
  for annee in $(seq 2012 2025); do
    telecharger "https://firms.modaps.eosdis.nasa.gov/data/country/viirs-snpp/$annee/viirs-snpp_${annee}_Morocco.csv" \
      "donnees/firms/viirs-snpp_${annee}_Morocco.csv" "$LICENCE_FIRMS" "VIIRS S-NPP, Maroc, $annee"
  done
}

# --- It3 : relief, occupation du sol et population, tuiles choisies d'après l'emprise de la zone d'étude (It1)
readonly LICENCE_DEM='Copernicus DEM : © DLR 2010-2014 et © Airbus 2014-2018, fourni sous COPERNICUS (UE, ESA), libre'
readonly LICENCE_CC_BY='CC BY 4.0'
tuiles_zone() {   # tuiles_zone <format SQL de nom> <pas en degrés> : noms des tuiles qui couvrent la zone
  requete "SELECT DISTINCT format('$1', CASE WHEN lat >= 0 THEN 'N' ELSE 'S' END, lpad(abs(lat)::text, 2, '0'),
                                        CASE WHEN lon >= 0 THEN 'E' ELSE 'W' END, lpad(abs(lon)::text, 3, '0'))
           FROM (SELECT ST_Transform(geom, 4326)::box2d AS b FROM feuxsig.zone_etude) z,
                generate_series(($2 * floor(ST_YMin(b) / $2))::int, ($2 * floor(ST_YMax(b) / $2))::int, $2) lat,
                generate_series(($2 * floor(ST_XMin(b) / $2))::int, ($2 * floor(ST_XMax(b) / $2))::int, $2) lon"
}
zone_construite() {   # la zone d'étude existe-t-elle déjà dans la base (It1) ?
  [ "$(requete "SELECT to_regclass('feuxsig.zone_etude') IS NOT NULL")" = t ] &&
    [ "$(requete 'SELECT count(*) FROM feuxsig.zone_etude')" = 1 ]
}
jeu_raster() {
  local tuile
  if ! zone_construite; then   # les tuiles dépendent de l'emprise de la zone : on reporte sans bloquer les autres jeux
    avertir "raster reporté : les tuiles se choisissent d'après la zone d'étude, absente de la base ${BASE:-$POSTGRES_DB}"
    REPORTES+=(raster)
    return
  fi
  for tuile in $(tuiles_zone 'Copernicus_DSM_COG_10_%s%s_00_%s%s_00_DEM' 1); do   # tuiles de 1°, 30 m
    telecharger "https://copernicus-dem-30m.s3.amazonaws.com/$tuile/$tuile.tif" "donnees/raster/dem/$tuile.tif" \
      "$LICENCE_DEM" 'MNT GLO-30'
  done
  for tuile in $(tuiles_zone '%s%s%s%s' 3); do                                    # tuiles de 3°, 10 m
    telecharger "https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/ESA_WorldCover_10m_2021_v200_${tuile}_Map.tif" \
      "donnees/raster/worldcover/ESA_WorldCover_10m_2021_v200_${tuile}_Map.tif" "$LICENCE_CC_BY, © ESA WorldCover 2021" 'occupation du sol'
  done
  telecharger https://data.worldpop.org/GIS/Population/Global_2000_2020/2020/MAR/mar_ppp_2020.tif \
    donnees/raster/worldpop.tif "$LICENCE_CC_BY, WorldPop" 'population 2020, 100 m (≈ 270 Mo)'
}

# --- It4 : archive VIIRS du bassin méditerranéen comme le prévoit le plan, S-NPP 2012-2025 plus NOAA-20 depuis
# 2018, par pays (téléchargement direct, sans attente de la demande d'archive FIRMS) ; régions Natural Earth.
# Nom FIRMS du produit:première année:nom lisible. NOAA-20 s'appelle viirs-jpss1 chez FIRMS (satellite « N20»).
readonly PRODUITS_VIIRS=(viirs-snpp:2012:S-NPP viirs-jpss1:2018:NOAA-20)
jeu_firms_med() {
  local produit nom debut libelle pays annee
  for produit in "${PRODUITS_VIIRS[@]}"; do
    IFS=: read -r nom debut libelle <<< "$produit"
    for pays in "${PAYS_MED[@]#*:}"; do
      for annee in $(seq "$debut" 2025); do
        telecharger "https://firms.modaps.eosdis.nasa.gov/data/country/$nom/$annee/${nom}_${annee}_${pays}.csv" \
          "donnees/firms_med/${nom}_${annee}_${pays}.csv" "$LICENCE_FIRMS" "VIIRS $libelle, $pays, $annee"
      done
    done
  done
}
jeu_ne() {
  telecharger https://naciscdn.org/naturalearth/10m/cultural/ne_10m_admin_1_states_provinces.zip \
    donnees/ne/ne_10m_admin_1_states_provinces.zip 'Domaine public, Natural Earth' 'régions et provinces, 1:10 m'
}

[ $# -gt 0 ] || erreur "jeux disponibles : $(declare -F | sed -n 's/^declare -f jeu_//p' | tr '\n' ' ')"
for jeu in "$@"; do   # noms vérifiés avant tout téléchargement
  declare -F "jeu_$jeu" > /dev/null || erreur "jeu inconnu : $jeu"
done
REPORTES=()
for jeu in "$@"; do
  "jeu_$jeu"
done
if [ ${#REPORTES[@]} -gt 0 ]; then
  avertir "à relancer après scripts/construire_base.sh it1 : scripts/telecharger_donnees.sh ${REPORTES[*]}"
  exit 1
fi
reussite "téléchargements terminés : $*"
