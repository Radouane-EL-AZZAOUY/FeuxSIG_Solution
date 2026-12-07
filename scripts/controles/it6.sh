#!/usr/bin/env bash
# It6 · Optimisation, diffusion et rendu — critères d'acceptation (chargé par scripts/verifier.sh)
# Restent manuels : page web dans le navigateur, projet QGIS ouvert sur l'autre poste, démo chronométrée.

tuile_centre_conforme() {   # code HTTP 200 et tuile non vide au centre de la province (zoom 10)
  local z x y reponse
  IFS='|' read -r z x y < <(requete 'SELECT z_, x, y FROM analyses.tuile_centre(10)')
  # fichier relatif : sous Git Bash, /dev/null n'est pas traduit pour curl (MSYS_NO_PATHCONV, commun.sh)
  reponse=$(curl -s -o donnees/.tuile_controle.pbf -w '%{http_code} %{size_download}' \
    "http://localhost:7800/analyses.tuile_risque/$z/$x/$y.pbf")
  rm -f donnees/.tuile_controle.pbf
  echo "tuile $z/$x/$y : $reponse"
  [ "${reponse%% *}" = 200 ] && [ "${reponse##* }" -gt 0 ]
}

section 'It6 · Optimisation, diffusion et rendu'
controle_valeur 'Élagage : une requête sur l été 2022 ne lit que feu_2022' feu_2022 \
  "SELECT tables_lues FROM analyses.mesure_derniere WHERE code = 'P1' AND etat = 'partitionnée'"
afficher        'P1 partitionnée / non partitionnée (ms, blocs)' \
  "SELECT string_agg(etat || ' ' || temps_ms || ' ms, ' || blocs_lus || ' blocs', ' · ' ORDER BY etat)
   FROM analyses.mesure_derniere WHERE code = 'P1'"
controle_valeur 'CLUSTER : R1 à R4 remesurées après CLUSTER' 4 \
  "SELECT count(*) FROM analyses.mesure_derniere WHERE etat = 'après CLUSTER' AND code IN ('R1', 'R2', 'R3', 'R4')"
afficher        'blocs lus avec index → après CLUSTER' \
  "SELECT string_agg(code || ' : ' || avant || ' → ' || apres, ' · ' ORDER BY code)
   FROM (SELECT code, max(blocs_lus) FILTER (WHERE etat = 'avec index') AS avant,
                      max(blocs_lus) FILTER (WHERE etat = 'après CLUSTER') AS apres
         FROM analyses.mesure_derniere GROUP BY code HAVING count(*) FILTER (WHERE etat = 'après CLUSTER') > 0) s"
afficher        'forêts : sommets avant → après simplification (gain %)' \
  "SELECT sommets_avant || ' → ' || sommets_apres || ' (' || gain_pct || ' %)' FROM analyses.simplification_forets"
controle_vrai   'Carte vectorisée : classes 1 à 4, morceaux de 256 sommets au plus' \
  "SELECT bool_and(classe BETWEEN 1 AND 4) AND max(ST_NPoints(geom)) <= 256 FROM analyses.risque_polygones"
controle        'Tuiles : pg_tileserv répond au centre de la province (code 200, tuile non vide)' tuile_centre_conforme
if ( python_qgis ) > /dev/null 2>&1; then   # QGIS sur le poste : on ouvre vraiment le projet
  controle      'Projet QGIS : chaque couche s ouvre et contient des données' pyqgis qgis/verifier_projet.py
else
  controle      'Projet QGIS généré (qgis/feuxsig.qgz ; QGIS absent, ouverture non vérifiée)' test -s qgis/feuxsig.qgz
fi
# Sur une sauvegarde restaurée, comme sur l'autre poste : scripts/tester_projet_qgis.sh

# Page web dans un vrai navigateur (Chrome ou Edge sans fenêtre) : couches dessinées, aucune erreur de console
if command -v node > /dev/null; then
  controle      'Page web : risque, douars et alertes dessinés, aucune erreur de console' \
    node web/capturer.mjs web/index.html donnees/.capture_controle.png --carte --requete "$(centre_carte)"
else
  printf '  \033[90mPage web : Node absent, à vérifier dans un navigateur (README, It6)\033[0m\n'
fi
