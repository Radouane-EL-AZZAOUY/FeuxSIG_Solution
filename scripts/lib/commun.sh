#!/usr/bin/env bash
# FeuxSIG — bibliothèque commune à tous les scripts (à sourcer, jamais à exécuter seule).
#
# Une seule implémentation de : la configuration (.env), l'accès à la base, les outils GDAL et le journal.
# Les scripts appellent ces fonctions et jamais docker ou psql directement : changer la façon
# d'atteindre la base ou les outils ne touche que ce fichier.

set -euo pipefail
# Git Bash (Windows) : ne pas réécrire les chemins des conteneurs (/sql/..., /donnees/...) en C:/...
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

RACINE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$RACINE"

# --- Journal (sur la sortie d'erreur, pour ne pas polluer les résultats)
info()     { printf '\033[36m•\033[0m %s\n' "$*" >&2; }
reussite() { printf '\033[32m✓\033[0m %s\n' "$*" >&2; }
avertir()  { printf '\033[33m! %s\033[0m\n' "$*" >&2; }
erreur()   { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

# --- Configuration : .env est la seule source des réglages
charger_env() {
  [ -f .env ] || erreur ".env absent : cp .env.example .env, puis l'adapter"
  set -a
  # shellcheck disable=SC1090
  source <(tr -d '\r' < .env)   # tolère un .env enregistré avec des fins de ligne Windows
  set +a
  : "${POSTGRES_DB:=feuxsig}" "${POSTGRES_USER:=feuxsig}" "${MACHINE:=inconnue}"
  : "${PROVINCE:?PROVINCE manquant dans .env}"
  : "${KAFKA_TOPIC:=detections_feux}" "${KAFKA_PARTITIONS:=3}" "${KAFKA_RETENTION_MS:=604800000}"
}
charger_env

# Dossier des données vu depuis les conteneurs db et gdal (même montage de ./donnees)
readonly DONNEES=/donnees

# Dossier des données du jeu en cours, vu du poste : donnees (réel) ou donnees/essai (JEU=essai)
dossier_donnees() { if [ "${JEU:-reel}" = essai ]; then echo donnees/essai; else echo donnees; fi; }

# Bassin méditerranéen (It4) : code ISO alpha-3 (Natural Earth) et nom des fichiers FIRMS par pays
readonly PAYS_MED=(MAR:Morocco DZA:Algeria TUN:Tunisia LBY:Libya EGY:Egypt ESP:Spain PRT:Portugal FRA:France
  ITA:Italy MLT:Malta GRC:Greece CYP:Cyprus TUR:Turkey SYR:Syria LBN:Lebanon ISR:Israel PSE:Palestine
  HRV:Croatia SVN:Slovenia BIH:Bosnia_and_Herzegovina MNE:Montenegro ALB:Albania)
PAYS_MED_SQL=$(printf "'%s'," "${PAYS_MED[@]%%:*}")
readonly PAYS_MED_SQL=${PAYS_MED_SQL%,}

# --- Services Docker
service_actif() { [ -n "$(docker compose ps --status running -q "$1" 2>/dev/null)" ]; }
exiger_service() {   # exiger_service <service> [commande de démarrage à suggérer]
  service_actif "$1" || erreur "service $1 arrêté : ${2:-docker compose up -d $1}"
}

# Mot de passe : PostgreSQL ne lit POSTGRES_PASSWORD qu'à la création du volume. psql_db passe par la socket
# locale du conteneur (sans mot de passe) ; GDAL, Sedona, Python et QGIS passent par le réseau, avec celui du .env.
mot_de_passe_accepte() {   # connexion réseau (-h db, authentification par mot de passe) avec le mot de passe du .env
  docker compose exec -T -e PGPASSWORD="$POSTGRES_PASSWORD" db \
    psql -X -h db -U "$POSTGRES_USER" -d postgres -tAc 'SELECT 1' > /dev/null 2>&1
}
exiger_base() {   # base démarrée et mot de passe du .env accepté (scripts dont les clients passent par le réseau)
  exiger_service db
  mot_de_passe_accepte ||
    erreur "la base refuse POSTGRES_PASSWORD du .env (modifié après la création du volume ?) : scripts/changer_mot_de_passe.sh"
}

# --- Base : psql tourne dans le conteneur db, aucun client PostgreSQL n'est requis sur le poste.
# Variables psql offertes à tous les scripts SQL : :'province' et :'machine'.
# BASE=<nom> redirige vers une autre base (tests, restauration).
# Avis du serveur masqués (« already exists, skipping » des scripts rejouables) ; avertissements et erreurs gardés.
psql_db() {
  docker compose exec -T -e PGOPTIONS='-c client_min_messages=warning' db psql -X -q -v ON_ERROR_STOP=1 \
    -U "$POSTGRES_USER" -d "${BASE:-$POSTGRES_DB}" \
    -v province="$PROVINCE" -v machine="$MACHINE" "$@"
}

# Résultat brut d'une requête, sans en-tête ni avis du serveur (NOTICE) mêlés au résultat
requete() { psql_db -tA -c 'SET client_min_messages = warning' -c "$1"; }

# Section [feuxsig] d'un fichier de service PostgreSQL (QGIS, psql) ; les autres sections sont gardées
ecrire_service_pg() {   # ecrire_service_pg <fichier> <base>
  local fichier=$1 base=$2
  mkdir -p "$(dirname "$fichier")"
  touch "$fichier"
  { awk 'BEGIN { garder = 1 } /^\[/ { garder = ($0 != "[feuxsig]") } garder' "$fichier"
    printf '[feuxsig]\nhost=localhost\nport=%s\ndbname=%s\nuser=%s\npassword=%s\n' \
      "${POSTGRES_PORT:-5432}" "$base" "$POSTGRES_USER" "$POSTGRES_PASSWORD"
  } > "$fichier.tmp"
  mv "$fichier.tmp" "$fichier"
}

executer_sql() {                      # executer_sql <chemin sous sql/> [options psql]
  local fichier=$1; shift
  [ -f "sql/$fichier" ] || erreur "sql/$fichier introuvable"
  info "sql/$fichier"
  psql_db -1 -f "/sql/$fichier" "$@"  # -1 : le script réussit en entier ou n'a aucun effet
}

# --- CSV : l'en-tête du fichier donne les colonnes, l'ordre peut donc varier d'un fichier à l'autre
importer_csv() {   # importer_csv <table> <fichier sous donnees/>
  local table=$1 fichier=$2 colonnes
  case $fichier in donnees/*) ;; *) erreur "$fichier : le fichier doit être sous donnees/" ;; esac
  colonnes=$(head -n 1 "$fichier" | sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r$//')   # sans BOM ni fin de ligne Windows
  info "$fichier → $table"
  psql_db -c "\\copy $table ($colonnes) FROM '$DONNEES/${fichier#donnees/}' WITH (FORMAT csv, HEADER true)"
}

copier_vers_csv() {   # copier_vers_csv <requête> > fichier.csv   (en-tête compris)
  psql_db -c "\\copy ($(tr -s ' \n' ' ' <<< "$1")) TO STDOUT WITH (FORMAT csv, HEADER true)"
}

# --- Documents : tableaux Markdown et blocs régénérés dans docs/
requete_md() {   # requete_md <requête> : résultat en tableau Markdown
  psql_db -A -F $'\t' -P footer=off -c "$1" | awk -F '\t' '
    { ligne = "|"; for (i = 1; i <= NF; i++) ligne = ligne " " $i " |"; print ligne }
    NR == 1 { sep = "|"; for (i = 1; i <= NF; i++) sep = sep " --- |"; print sep }'
}

remplacer_bloc() {   # remplacer_bloc <fichier> <bloc> <contenu> : texte entre <!-- auto:bloc --> et <!-- /auto:bloc -->
  local fichier=$1 bloc=$2
  grep -q "<!-- auto:$bloc -->" "$fichier" || erreur "$fichier : marqueur <!-- auto:$bloc --> absent"
  CONTENU=$3 awk -v debut="<!-- auto:$bloc -->" -v fin="<!-- /auto:$bloc -->" '
    $0 == debut { print; print ENVIRON["CONTENU"]; dedans = 1; next }
    $0 == fin   { dedans = 0 }
    !dedans     { print }' "$fichier" > "$fichier.tmp"
  mv "$fichier.tmp" "$fichier"
}

# --- raster2pgsql : absent de l'image postgis/postgis, il vient des binaires PostGIS du poste (labs) ;
# sa sortie SQL est envoyée au psql du conteneur.
raster_vers_base() {   # raster_vers_base <fichier du poste> <table> [options raster2pgsql]
  local fichier=$1 table=$2; shift 2
  command -v raster2pgsql > /dev/null || erreur "raster2pgsql absent du poste : installer les binaires PostGIS (labs)"
  raster2pgsql "$@" "$fichier" "$table" | psql_db
}

# --- Python du flux temps réel (It5) : environnement .venv du projet, avec kafka/requirements.txt
python_flux() {
  local p
  for p in .venv/Scripts/python.exe .venv/bin/python; do
    if [ -x "$RACINE/$p" ]; then echo "$RACINE/$p"; return; fi
  done
  erreur "environnement Python absent : python -m venv .venv puis pip install -r kafka/requirements.txt (README, It5)"
}

# Arrêt brutal d'un processus lancé en arrière-plan et de ses enfants. Sous Windows, .venv\Scripts\python.exe
# est un lanceur qui démarre le vrai interpréteur en processus enfant : tuer le lanceur seul laisserait l'enfant
# tourner. taskkill /T arrête tout l'arbre (chemins non traduits : MSYS_NO_PATHCONV, d'où /F et non //F).
arreter_processus() {   # arreter_processus <pid bash>
  local pid=$1
  if [ -r "/proc/$pid/winpid" ] && command -v taskkill > /dev/null; then
    taskkill /F /T /PID "$(cat "/proc/$pid/winpid")" > /dev/null 2>&1 || true
  else
    pkill -KILL -P "$pid" 2> /dev/null || true
    kill -KILL "$pid" 2> /dev/null || true
  fi
  wait "$pid" 2> /dev/null || true
}

# --- Flux temps réel : attendre que les détections rejouées soient en base (au plus <délai> secondes)
attendre_feux() {   # attendre_feux <début> <fin> <feux attendus> [délai, défaut 180]
  local i
  for i in $(seq "${4:-180}"); do
    [ "$(requete "SELECT count(*) FROM feuxsig.feu WHERE date_acq BETWEEN '$1' AND '$2'")" -ge "$3" ] && return 0
    sleep 1
  done
  return 1
}

# --- Carte web : paramètres d'adresse centrés sur la province (contrôle It6, répétition de la démo)
centre_carte() {
  requete "SELECT 'centre=' || round(ST_X(c)::numeric, 3) || ',' || round(ST_Y(c)::numeric, 3) || '&zoom=9'
           FROM (SELECT ST_Transform(ST_PointOnSurface(geom), 4326) AS c FROM feuxsig.province) p"
}

# --- PyQGIS : le Python de QGIS (python-qgis*.bat sous Windows, python3 ailleurs ou QGIS_PYTHON)
python_qgis() {
  local p=${QGIS_PYTHON:-}
  [ -n "$p" ] || p=$(compgen -G '/c/Program Files/QGIS*/bin/python-qgis*.bat' | sort | tail -n 1 || true)
  [ -n "$p" ] || p=$(command -v python3 || true)
  [ -n "$p" ] || erreur "Python de QGIS introuvable : définir QGIS_PYTHON"
  echo "$p"
}
# pyqgis <script.py> [arguments] : le service PostgreSQL « feuxsig » pointe vers ${BASE:-POSTGRES_DB}, le temps du script
pyqgis() {
  local service=donnees/.pg_service_qgis.conf code=0
  ecrire_service_pg "$service" "${BASE:-$POSTGRES_DB}"
  PGSERVICEFILE=$(cygpath -w "$RACINE/$service" 2> /dev/null || echo "$RACINE/$service") "$(python_qgis)" "$@" || code=$?
  rm -f "$service"
  return "$code"
}

# --- Kafka : administration dans le conteneur kafka
kafka_topics() { docker compose exec -T kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 "$@"; }

# --- Outils GDAL : conteneur à la demande, fichiers désignés par $DONNEES/...
gdal() { docker compose run --rm -T gdal "$@"; }
connexion_ogr() { printf 'PG:dbname=%s' "${BASE:-$POSTGRES_DB}"; }  # hôte et identifiants : variables PG* du service
