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

# --- It3 : validation de la carte de risque (docs/validation.md)
rapport_validation() {
  remplacer_bloc docs/validation.md validation "$(requete_md "
    SELECT annee_test AS \"année testée\", feux_test AS \"feux à moins de 1 km d'une forêt\",
           round(100 * part_feux_classe_3_4, 1) AS \"feux en classe 3-4 (%)\",
           round(100 * part_surface_3_4, 1) AS \"surface en classe 3-4 (%)\", gain,
           to_char(calcule_le, 'YYYY-MM-DD') AS date
    FROM analyses.validation ORDER BY annee_test")"
  remplacer_bloc docs/validation.md repartition "$(requete_md "
    SELECT (vc).value AS classe, (ARRAY['faible', 'moyen', 'élevé', 'critique'])[(vc).value::int] AS niveau,
           (vc).count AS pixels, round((vc).count / 100.0) AS km2,
           round(100.0 * (vc).count / sum((vc).count) OVER (), 1) AS \"part (%)\"
    FROM (SELECT ST_ValueCount(rast, 1) AS vc FROM analyses.risque) s ORDER BY 1")"
}

# --- It2, It4, It6 : toutes les mesures (docs/mesures.md), dernière mesure de chaque requête dans chaque état
rapport_mesures() {
  remplacer_bloc docs/mesures.md mesures "$(
    requete_md "SELECT code AS requete, etat, temps_ms AS \"exécution (ms)\",
                       coalesce(planification_ms::text, '—') AS \"planification (ms)\", blocs_lus AS \"blocs lus\",
                       coalesce(regexp_replace(index_utilises, '(feu_[0-9]{4}_geom_idx, )*feu_[0-9]{4}_geom_idx',
                                               'feu_AAAA_geom_idx (chaque partition)'), '—') AS index,
                       volume, machine, to_char(mesure_le, 'YYYY-MM-DD') AS date
                FROM analyses.mesure_derniere
                ORDER BY code, array_position(ARRAY['sans index', 'avec index', 'après CLUSTER'], etat) NULLS LAST, etat"
    echo
    requete_md "SELECT code AS requete, libelle FROM analyses.requete_repere ORDER BY code"
  )"
}

# --- It5 : latence de la chaîne temps réel (docs/mesures.md)
rapport_latence() {
  remplacer_bloc docs/mesures.md latence "$(requete_md "
    SELECT DISTINCT ON (phase) phase AS \"rejeu de juillet 2022\", feux, alertes,
           to_char(mediane, 'MI:SS.MS') AS \"médiane (min:s)\", to_char(p95, 'MI:SS.MS') AS \"95e centile (min:s)\",
           to_char(note_le, 'YYYY-MM-DD') AS date
    FROM analyses.essai_flux ORDER BY phase DESC, id DESC")"
}

# --- It4 : Sedona contre PostGIS (docs/mesures.md)
rapport_sedona() {
  remplacer_bloc docs/mesures.md sedona "$(
    requete_md "SELECT strategie AS \"stratégie Sedona\", secondes AS \"temps (s, 2e exécution)\", total AS \"détections jointes\",
                       operateur AS \"opérateur du plan\", detections AS \"volume\", partitions
                FROM analyses.sedona_strategies ORDER BY secondes"
    echo
    requete_md "SELECT 'PostGIS indexé' AS moteur, round(temps_ms / 1000, 2) AS \"temps (s, 2e exécution)\", volume, machine
                FROM analyses.mesure_derniere WHERE code = 'S1'"
  )"
}

[ $# -gt 0 ] || erreur "rapports disponibles : $(declare -F | sed -n 's/^declare -f rapport_//p' | tr '\n' ' ')"
for r in "$@"; do
  declare -F "rapport_$r" > /dev/null || erreur "rapport inconnu : $r"
  "rapport_$r"
  reussite "rapport $r mis à jour"
done
