#!/usr/bin/env bash
# It6 · Critère « QGIS » : le projet s'ouvre sur une base restaurée et toutes ses couches s'affichent.
#   scripts/tester_projet_qgis.sh                 restaure sauvegardes/feuxsig_final.dump dans une base à part,
#                                                 y ouvre qgis/feuxsig.qgz, puis supprime la copie
#   scripts/tester_projet_qgis.sh it5             même chose avec sauvegardes/it5.dump
# C'est la situation de l'autre poste : une base remplie par pg_restore et le seul nom de service dans le projet.
source "$(dirname "$0")/lib/commun.sh"
nom=${1:-feuxsig_final}
copie=feuxsig_restauree
exiger_service db

"$RACINE/scripts/restaurer.sh" "$nom" "$copie" --remplacer
info "ouverture de qgis/feuxsig.qgz sur la base restaurée ($copie)"
code=0
BASE=$copie pyqgis qgis/verifier_projet.py || code=$?
docker compose exec -T db dropdb -U "$POSTGRES_USER" --force "$copie"
[ "$code" -eq 0 ] || erreur "projet QGIS : couche invalide ou vide sur la base restaurée"
reussite "projet QGIS : toutes les couches s'affichent sur la sauvegarde $nom restaurée"
