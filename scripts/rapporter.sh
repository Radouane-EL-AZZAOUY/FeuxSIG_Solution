#!/usr/bin/env bash
# Régénère les parties automatiques des documents de docs/ à partir de la base.
#   scripts/rapporter.sh qualite
# Seul le texte entre <!-- auto:<bloc> --> et <!-- /auto:<bloc> --> est remplacé : les notes écrites
# à la main autour restent. Chaque rapport est une fonction rapport_<nom>.
source "$(dirname "$0")/lib/commun.sh"
exiger_service db

# --- It1 : qualité des données (docs/qualite.md)
rapport_qualite() {
  remplacer_bloc docs/qualite.md qualite "$(
    echo "Calculé le $(requete "SELECT to_char(max(calcule_le), 'YYYY-MM-DD HH24:MI') FROM analyses.qualite") par \`sql/03_qualite.sql\` ; province : $PROVINCE."
    echo
    requete_md "SELECT table_nom AS \"table\", entites, types, srid, invalides, vides FROM analyses.qualite ORDER BY 1"
    echo
    requete_md "SELECT 'douars sans commune' AS controle, count(*)::text AS valeur FROM feuxsig.douar WHERE id_commune IS NULL
                UNION ALL SELECT 'communes hors province (bande de 10 km)', count(*)::text FROM feuxsig.commune WHERE id_province IS NULL
                UNION ALL SELECT 'casernes ' || source, count(*)::text FROM feuxsig.caserne GROUP BY source
                UNION ALL SELECT 'feux ' || min(extract(year FROM date_acq)) || '–' || max(extract(year FROM date_acq)), count(*)::text FROM feuxsig.feu"
  )"
}

[ $# -gt 0 ] || erreur "rapports disponibles : $(declare -F | sed -n 's/^declare -f rapport_//p' | tr '\n' ' ')"
for r in "$@"; do
  declare -F "rapport_$r" > /dev/null || erreur "rapport inconnu : $r"
  "rapport_$r"
  reussite "rapport $r mis à jour"
done
