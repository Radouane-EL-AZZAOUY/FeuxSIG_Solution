#!/usr/bin/env bash
# T0.8 · Déclare la base dans le fichier de service PostgreSQL du poste (section [feuxsig]),
# utilisé par QGIS (« Service : feuxsig ») et par le projet qgis/feuxsig.qgz.
# Le mot de passe reste sur le poste, jamais dans le projet ni dans Git.
#   scripts/configurer_service_pg.sh            fichier standard du poste
#   scripts/configurer_service_pg.sh <fichier>  autre fichier (PGSERVICEFILE)
source "$(dirname "$0")/lib/commun.sh"

if [ -n "${1:-}" ]; then fichier=$1
elif [ -n "${APPDATA:-}" ]; then fichier="$APPDATA/postgresql/.pg_service.conf"   # Windows
else fichier="$HOME/.pg_service.conf"; fi

ecrire_service_pg "$fichier" "${BASE:-$POSTGRES_DB}"
reussite "service [feuxsig] écrit dans $fichier (base ${BASE:-$POSTGRES_DB}, port $POSTGRES_PORT)"
