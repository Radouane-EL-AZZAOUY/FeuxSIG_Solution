#!/usr/bin/env bash
# Critères d'acceptation automatisés.
#   scripts/verifier.sh             toutes les itérations disponibles
#   scripts/verifier.sh it0 it2     seulement celles-ci
source "$(dirname "$0")/lib/commun.sh"
source scripts/lib/controles.sh

iterations=("$@")
if [ ${#iterations[@]} -eq 0 ]; then
  mapfile -t iterations < <(ls scripts/controles | sed -n 's/\.sh$//p' | sort)
fi

for it in "${iterations[@]}"; do
  [ -f "scripts/controles/$it.sh" ] || erreur "aucun contrôle pour $it (scripts/controles/$it.sh)"
  # shellcheck disable=SC1090
  source "scripts/controles/$it.sh"
done

bilan
