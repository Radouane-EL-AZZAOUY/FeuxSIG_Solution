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

# --- Services Docker
service_actif() { [ -n "$(docker compose ps --status running -q "$1" 2>/dev/null)" ]; }
exiger_service() {   # exiger_service <service> [commande de démarrage à suggérer]
  service_actif "$1" || erreur "service $1 arrêté : ${2:-docker compose up -d $1}"
}

# --- Base : psql tourne dans le conteneur db, aucun client PostgreSQL n'est requis sur le poste.
# Variables psql offertes à tous les scripts SQL : :'province' et :'machine'.
# BASE=<nom> redirige vers une autre base (tests, restauration).
psql_db() {
  docker compose exec -T db psql -X -q -v ON_ERROR_STOP=1 \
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

# --- Kafka : administration dans le conteneur kafka
kafka_topics() { docker compose exec -T kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 "$@"; }

# --- Outils GDAL : conteneur à la demande, fichiers désignés par $DONNEES/...
gdal() { docker compose run --rm -T gdal "$@"; }
connexion_ogr() { printf 'PG:dbname=%s' "$POSTGRES_DB"; }  # hôte et identifiants : variables PG* du service
