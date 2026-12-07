#!/usr/bin/env bash
# Exécute un ou plusieurs scripts SQL du dépôt dans la base, chacun en une transaction.
#   scripts/executer_sql.sh analyses/mesures_index.sql
#   BASE=feuxsig_test scripts/executer_sql.sh 03_qualite.sql
source "$(dirname "$0")/lib/commun.sh"
[ $# -gt 0 ] || erreur "usage : scripts/executer_sql.sh <chemin sous sql/>..."
exiger_service db
for fichier in "$@"; do
  executer_sql "${fichier#sql/}"
done
