#!/usr/bin/env bash
# It5 · Essai complet du flux (T5.7, T5.8) sur juillet 2022, en deux phases notées dans analyses.essai_flux :
#   1. rejeu sans interruption : latence de notre chaîne et nombres de référence (feux, alertes) ;
#   2. même rejeu, consommateur tué au milieu puis relancé : mêmes nombres attendus, aucune alerte perdue.
#   scripts/tester_flux.sh [accélération]      (défaut 36000 : un mois de données en 75 s environ)
source "$(dirname "$0")/lib/commun.sh"
acceleration=${1:-36000}
DEBUT=2022-07-01
FIN=2022-07-31
REJEU=donnees/rejeu_2022_07.csv
exiger_service db
exiger_service kafka 'docker compose --profile temps-reel up -d'
PY=$(python_flux)
export POSTGRES_DB=${BASE:-$POSTGRES_DB}   # le producteur et le consommateur visent la même base que les contrôles

"$RACINE/scripts/exporter_rejeu.sh" "$DEBUT" "$FIN" "$REJEU"
ATTENDUS=$(($(wc -l < "$REJEU") - 1))   # détections distinctes de la zone : autant de feux attendus en base

attendre_feux() {   # attend que la période compte tous les feux attendus (au plus 3 minutes)
  local i
  for i in $(seq 180); do
    [ "$(requete "SELECT count(*) FROM feuxsig.feu WHERE date_acq BETWEEN '$DEBUT' AND '$FIN'")" -ge "$ATTENDUS" ] && return 0
    sleep 1
  done
  erreur "$ATTENDUS feux attendus, pas tous arrivés en 3 minutes (voir donnees/consommateur_*.log)"
}

rejouer() {   # rejouer <phase> <secondes avant d'interrompre le consommateur, 0 : jamais>
  local phase=$1 interrompre=$2 conso prod
  info "phase « $phase » : vidage de la période, consommateur, producteur ($ATTENDUS détections)"
  requete "SELECT feuxsig.vider_periode('$DEBUT', '$FIN')" > /dev/null
  "$PY" kafka/consommateur.py > "donnees/consommateur_$interrompre.log" 2>&1 &
  conso=$!
  "$PY" kafka/producteur.py rejeu "$REJEU" --acceleration "$acceleration" > donnees/producteur.log 2>&1 &
  prod=$!
  if [ "$interrompre" -gt 0 ]; then
    sleep "$interrompre"
    kill -9 "$conso" 2> /dev/null || true   # arrêt brutal, sans fermeture propre ni validation en cours
    wait "$conso" 2> /dev/null || true
    info "consommateur tué après $interrompre s ; relance (reprise aux offsets validés)"
    "$PY" kafka/consommateur.py >> "donnees/consommateur_$interrompre.log" 2>&1 &
    conso=$!
  fi
  wait "$prod"
  attendre_feux
  kill "$conso" 2> /dev/null || true        # tout est en base et chaque offset est validé
  wait "$conso" 2> /dev/null || true
  requete "SELECT phase || ' : ' || feux || ' feux, ' || alertes || ' alertes, latence médiane ' || mediane || ', p95 ' || p95
           FROM analyses.noter_essai_flux('$phase', '$DEBUT', '$FIN')"
}

rejouer 'sans interruption' 0
rejouer 'avec interruption' 20

source scripts/lib/controles.sh
source scripts/controles/it5.sh
bilan
