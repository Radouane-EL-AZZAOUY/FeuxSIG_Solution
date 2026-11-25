#!/usr/bin/env bash
# Restauration d'une sauvegarde dans une base, à l'intérieur du conteneur db
# (donc avec la même version de PostgreSQL que la sauvegarde).
#   scripts/restaurer.sh it1 feuxsig_test           crée feuxsig_test (refus si elle existe)
#   scripts/restaurer.sh it1 feuxsig --remplacer    remplace une base existante
source "$(dirname "$0")/lib/commun.sh"
nom=${1:?usage : scripts/restaurer.sh <nom de la sauvegarde> <base> [--remplacer]}
base=${2:?usage : scripts/restaurer.sh <nom de la sauvegarde> <base> [--remplacer]}
remplacer=${3:-}
[ -s "sauvegardes/$nom.dump" ] || erreur "sauvegardes/$nom.dump introuvable"
exiger_service db

existe=$(BASE=postgres requete "SELECT count(*) FROM pg_database WHERE datname = '$base'")
if [ "$existe" = 1 ]; then
  [ "$remplacer" = --remplacer ] || erreur "la base $base existe : ajouter --remplacer pour l'écraser"
  info "suppression de la base $base"
  docker compose exec -T db dropdb -U "$POSTGRES_USER" --force "$base"
fi
docker compose exec -T db createdb -U "$POSTGRES_USER" -T template0 "$base"
docker compose exec -T db pg_restore -U "$POSTGRES_USER" -d "$base" --exit-on-error "/sauvegardes/$nom.dump"
reussite "sauvegardes/$nom.dump restaurée dans la base $base"
