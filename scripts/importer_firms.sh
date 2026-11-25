#!/usr/bin/env bash
# F1 · Import des CSV FIRMS (donnees/firms/*.csv) dans brut.firms · It1 · A
# Rejouable : la table brute est recréée puis rechargée en entier.
source "$(dirname "$0")/lib/commun.sh"
exiger_service db

shopt -s nullglob
fichiers=(donnees/firms/*.csv)
[ ${#fichiers[@]} -gt 0 ] || erreur "aucun CSV dans donnees/firms : scripts/telecharger_donnees.sh firms"

executer_sql brut/firms.sql
for f in "${fichiers[@]}"; do
  importer_csv brut.firms "$f"
done
psql_db -c "SELECT extract(year FROM acq_date)::int AS annee, satellite, count(*) AS detections
            FROM brut.firms GROUP BY 1, 2 ORDER BY 1, 2"
