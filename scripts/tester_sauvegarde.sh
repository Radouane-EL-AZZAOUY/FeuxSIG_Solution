#!/usr/bin/env bash
# Définition de terminé n° 5 : la sauvegarde d'une itération se restaure et donne les mêmes chiffres.
#   scripts/tester_sauvegarde.sh it1
# Sauvegarde la base, la restaure dans une base temporaire, compare les rapports qualité, puis supprime la copie.
source "$(dirname "$0")/lib/commun.sh"
nom=${1:?usage : scripts/tester_sauvegarde.sh <nom>   (par exemple it1)}
copie=feuxsig_restauree

"$RACINE/scripts/sauvegarder.sh" "$nom"
"$RACINE/scripts/restaurer.sh" "$nom" "$copie" --remplacer

RAPPORT='SELECT table_nom, entites, types, srid, invalides, vides FROM analyses.rapport_qualite() ORDER BY 1'
origine=$(requete "$RAPPORT")
restauree=$(BASE=$copie requete "$RAPPORT")
docker compose exec -T db dropdb -U "$POSTGRES_USER" --force "$copie"

if [ "$origine" = "$restauree" ]; then
  reussite "sauvegarde $nom : restauration conforme, rapport qualité identique"
else
  diff <(echo "$origine") <(echo "$restauree") >&2 || true
  erreur "sauvegarde $nom : la base restaurée diffère"
fi
