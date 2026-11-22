#!/usr/bin/env bash
# Reconstruit la base à partir des scripts du dépôt, sans manipulation à la main.
#   scripts/construire_base.sh                 toutes les itérations, dans l'ordre
#   scripts/construire_base.sh it2 it3         seulement les étapes de ces itérations
#   scripts/construire_base.sh --neuve [...]   supprime d'abord brut, feuxsig et analyses
#
# Chaque itération déclare ses étapes dans une fonction etapes_itN : ajouter une itération,
# c'est ajouter une fonction, sans toucher au moteur ni aux autres itérations.
source "$(dirname "$0")/lib/commun.sh"

# --- Vocabulaire des étapes
sql()    { executer_sql "$@"; }
script() { local s=$1; shift; info "scripts/$s"; "$RACINE/scripts/$s" "$@"; }

# --- Étapes de chaque itération
etapes_it0() {
  sql 00_extensions.sql
}

# --- Moteur
iterations_connues() { declare -F | sed -n 's/^declare -f etapes_\(it[0-9]*\)$/\1/p' | sort; }

neuve=false
iterations=()
for arg in "$@"; do
  case $arg in
    --neuve) neuve=true ;;
    it[0-9]*) declare -F "etapes_$arg" > /dev/null || erreur "itération inconnue : $arg"; iterations+=("$arg") ;;
    *) erreur "argument inconnu : $arg (attendu : --neuve, it0, it1...)" ;;
  esac
done
[ ${#iterations[@]} -gt 0 ] || mapfile -t iterations < <(iterations_connues)

exiger_service db
if $neuve; then
  info "suppression des schémas brut, feuxsig et analyses"
  requete 'DROP SCHEMA IF EXISTS analyses, feuxsig, brut CASCADE' > /dev/null
  [ "${iterations[0]}" = it0 ] || iterations=(it0 "${iterations[@]}")
fi

for it in "${iterations[@]}"; do
  info "=== $it"
  "etapes_$it"
done
reussite "base construite : ${iterations[*]}"
