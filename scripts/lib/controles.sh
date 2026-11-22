#!/usr/bin/env bash
# FeuxSIG — vocabulaire des contrôles d'acceptation (à sourcer après commun.sh).
#
# Chaque itération déclare ses critères dans scripts/controles/itN.sh avec les fonctions ci-dessous ;
# scripts/verifier.sh les charge puis fait le bilan. Ajouter une itération = ajouter un fichier,
# sans modifier ni le moteur ni les autres itérations.

NB_OK=0
NB_ECHEC=0

section() { printf '\n\033[1m%s\033[0m\n' "$*"; }

_ok()    { printf '  \033[32mOK   \033[0m %s\n' "$1"; NB_OK=$((NB_OK + 1)); }
_echec() { printf '  \033[31mECHEC\033[0m %s%s\n' "$1" "${2:+  — $2}"; NB_ECHEC=$((NB_ECHEC + 1)); }

# controle <libellé> <commande...> : réussit si la commande réussit
controle() {
  local libelle=$1 sortie; shift
  if sortie=$("$@" 2>&1); then _ok "$libelle"; else _echec "$libelle" "$(tail -n 1 <<< "$sortie")"; fi
}

# controle_valeur <libellé> <attendu> <requête SQL> : la requête doit renvoyer exactement <attendu>
controle_valeur() {
  local libelle=$1 attendu=$2 obtenu
  obtenu=$(requete "$3" 2>&1) || true
  if [ "$obtenu" = "$attendu" ]; then _ok "$libelle"
  else _echec "$libelle" "attendu « $attendu », obtenu « $(tail -n 1 <<< "${obtenu:-rien}") »"; fi
}

# controle_vrai <libellé> <requête SQL booléenne>
controle_vrai() { controle_valeur "$1" t "$2"; }

# afficher <titre> <requête SQL> : montre un résultat à lire (ne compte ni OK ni ECHEC)
afficher() { printf '  \033[90m%s\033[0m\n' "$1"; requete "$2" | sed 's/^/        /'; }

bilan() {
  printf '\n%d contrôle(s) OK, %d en échec\n' "$NB_OK" "$NB_ECHEC"
  [ "$NB_ECHEC" -eq 0 ]
}
