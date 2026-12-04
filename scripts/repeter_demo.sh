#!/usr/bin/env bash
# It6 · T6.11 · Répétition technique de la démo (docs/demo.md) : chaque étape est exécutée sur la base, chronométrée
# et comparée à son temps de parole ; le tableau des résultats remplace le bloc auto:repetition de docs/demo.md.
#   docker compose --profile temps-reel --profile web up -d && scripts/repeter_demo.sh
# Ne remplace pas la répétition orale, chronomètre en main : elle garantit que chaque commande marche le jour J.
# L'étape 3 rejoue du 12 au 14 juillet 2022 : la carte montre ensuite des alertes « des dernières 24 h ».
source "$(dirname "$0")/lib/commun.sh"
exiger_base
exiger_service kafka 'docker compose --profile temps-reel up -d'
exiger_service tuiles 'docker compose --profile web up -d'
PY=$(python_flux)
export POSTGRES_DB=${BASE:-$POSTGRES_DB}
DEBUT=2022-07-12
FIN=2022-07-14
REJEU=donnees/rejeu_demo.csv
mkdir -p donnees/demo

# --- Les six étapes du scénario, une fonction chacune
carte_web() {
  node web/capturer.mjs web/index.html donnees/demo/1_carte.png --carte --requete "$(centre_carte)"
}
douars_prioritaires() {
  psql_db -c "SELECT rang, nom, niveau, round(dist_caserne_m) AS caserne_m, population_500m
              FROM analyses.douars_prioritaires ORDER BY rang LIMIT 10"
}
rejeu_kafka() {
  local attendus conso
  "$RACINE/scripts/exporter_rejeu.sh" "$DEBUT" "$FIN" "$REJEU"
  attendus=$(($(wc -l < "$REJEU") - 1))
  requete "SELECT feuxsig.vider_periode('$DEBUT', '$FIN')" > /dev/null
  "$PY" kafka/consommateur.py > donnees/demo/consommateur.log 2>&1 &
  conso=$!
  "$PY" kafka/producteur.py rejeu "$REJEU" --acceleration 3600 > donnees/demo/producteur.log 2>&1
  attendre_feux "$DEBUT" "$FIN" "$attendus" 120 || { arreter_processus "$conso"; return 1; }
  arreter_processus "$conso"
  requete "SELECT count(*) || ' alertes actives sur la carte' FROM analyses.alertes_actives"
  [ "$(requete 'SELECT count(*) FROM analyses.alertes_actives')" -gt 0 ] &&
    node web/capturer.mjs web/index.html donnees/demo/3_alertes.png --carte --requete "$(centre_carte)"
}
sedona_postgis() {
  [ "$(requete 'SELECT count(*) FROM analyses.sedona_strategies')" = 3 ] &&
    psql_db -c "SELECT strategie, secondes, operateur FROM analyses.sedona_strategies ORDER BY secondes" &&
    psql_db -c "SELECT etat, round(temps_ms / 1000, 1) AS secondes FROM analyses.mesure_derniere WHERE code = 'S1'"
}
index_partitions() {
  local plan
  psql_db -c "SELECT code, etat, temps_ms, blocs_lus FROM analyses.mesure_derniere WHERE code = 'R1' ORDER BY mesure_le"
  plan=$(requete "EXPLAIN SELECT count(*) FROM feuxsig.feu WHERE date_acq BETWEEN '2022-06-01' AND '2022-09-30'")
  echo "$plan"
  grep -q 'feu_2022' <<< "$plan" && ! grep -qE 'feu_20(1[0-9]|2[013-9])' <<< "$plan"   # seule feu_2022 est lue
}
validation() {
  psql_db -c "SELECT annee_test, feux_test, part_feux_classe_3_4, part_surface_3_4, gain FROM analyses.validation"
}

# --- Moteur : exécution, chronométrage, bilan
LIGNES=()
TOTAL=0
ECHECS=0
etape() {   # etape <numéro> <titre> <temps de parole en s> <fonction>
  local numero=$1 titre=$2 budget=$3 debut duree etat=OK
  info "étape $numero : $titre"
  debut=$(date +%s)
  "$4" || { etat=ECHEC; ECHECS=$((ECHECS + 1)); }
  duree=$(($(date +%s) - debut))
  TOTAL=$((TOTAL + budget))
  LIGNES+=("| $numero | $titre | $duree s | $budget s | $etat |")
}

etape 1 'Carte web : risque, douars, alertes' 60 carte_web
etape 2 'F5 : les 10 douars prioritaires' 120 douars_prioritaires
etape 3 'Rejeu Kafka : détection → alerte sur la carte' 120 rejeu_kafka
etape 4 'Sedona contre PostGIS' 120 sedona_postgis
etape 5 'Index et élagage des partitions' 120 index_partitions
etape 6 'Validation sur 2022' 60 validation

remplacer_bloc docs/demo.md repetition "$(
  echo "Répétition technique du $(date +%F) (\`scripts/repeter_demo.sh\`), base ${BASE:-$POSTGRES_DB} : $((${#LIGNES[@]} - ECHECS)) étape(s) sur ${#LIGNES[@]} réussie(s), temps de parole prévu $((TOTAL / 60)) min. Captures dans \`donnees/demo/\`."
  echo
  echo '| Étape | Ce qui est vérifié | Exécution | Temps de parole | Résultat |'
  echo '| --- | --- | --- | --- | --- |'
  printf '%s\n' "${LIGNES[@]}"
)"
[ "$ECHECS" -eq 0 ] || erreur "$ECHECS étape(s) en échec : voir docs/demo.md et donnees/demo/"
reussite "répétition technique : les 6 étapes passent ; reste la répétition orale, chronomètre en main"
