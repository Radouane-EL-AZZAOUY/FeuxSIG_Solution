#!/usr/bin/env bash
# It4 · Chaîne Big Data complète : Sedona (T4.3 à T4.7), cohérence avec It3 (T4.8), PostGIS seul (T4.9).
#   scripts/executer_sedona.sh                 archive réelle (donnees/firms_med, donnees/sedona)
#   scripts/executer_sedona.sh donnees/essai   jeu d'essai (scripts/generer_essai_med.sh)
source "$(dirname "$0")/lib/commun.sh"
dossier=${1:-donnees}
exiger_service db
exiger_service sedona 'docker compose --profile bigdata up -d'

espace=/opt/workspace/${dossier}
info 'Sedona : chargement, trois stratégies de jointure, récurrence, écriture JDBC'
docker compose exec -T -e PGDATABASE="${BASE:-$POSTGRES_DB}" sedona python3 /opt/workspace/sedona/01_recurrence.py \
  --feux "$espace/firms_med/*.csv" --regions "$espace/sedona/regions_med.csv"

executer_sql bigdata/coherence.sql
"$RACINE/scripts/importer_firms_med.sh" "$dossier"
executer_sql bigdata/postgis_comparaison.sql
