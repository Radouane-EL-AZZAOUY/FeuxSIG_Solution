#!/usr/bin/env bash
# Sauvegarde de la base au format personnalisé de pg_dump : sauvegardes/<nom>.dump (hors Git).
#   scripts/sauvegarder.sh it1
source "$(dirname "$0")/lib/commun.sh"
nom=${1:?usage : scripts/sauvegarder.sh <nom>   (par exemple it1)}
exiger_service db

mkdir -p sauvegardes
docker compose exec -T db pg_dump -U "$POSTGRES_USER" -d "${BASE:-$POSTGRES_DB}" -F c -f "/sauvegardes/$nom.dump"
reussite "sauvegardes/$nom.dump ($(du -h "sauvegardes/$nom.dump" | cut -f1))"
