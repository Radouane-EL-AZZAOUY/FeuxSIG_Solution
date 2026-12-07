#!/usr/bin/env bash
# Reconstruit la base à partir des scripts du dépôt, sans manipulation à la main.
#   scripts/construire_base.sh                 toutes les itérations, dans l'ordre
#   scripts/construire_base.sh it2 it3         seulement les étapes de ces itérations
#   scripts/construire_base.sh --neuve [...]   supprime d'abord brut, feuxsig et analyses
#   JEU=essai BASE=feuxsig_essai scripts/construire_base.sh --neuve   jeu d'essai synthétique, sans téléchargement
#
# Chaque itération déclare ses étapes dans une fonction etapes_itN : ajouter une itération,
# c'est ajouter une fonction, sans toucher au moteur ni aux autres itérations.
source "$(dirname "$0")/lib/commun.sh"

# --- Vocabulaire des étapes
sql()    { executer_sql "$@"; }
script() { local s=$1; shift; info "scripts/$s"; "$RACINE/scripts/$s" "$@"; }

# Données d'entrée : la chaîne dépend de cette étape, pas de leur provenance.
#   JEU=reel (défaut) : imports des fichiers téléchargés ; JEU=essai : jeu synthétique de tests/jeu_essai/
donnees() {   # donnees vecteur|raster
  case "${JEU:-reel}:$1" in
    reel:vecteur)  script importer_vecteur.sh; script importer_firms.sh; script importer_casernes.sh ;;
    essai:vecteur) sql brut/firms.sql; sql brut/casernes_complement.sql; jeu_essai vecteur ;;
    reel:raster)   script preparer_raster.sh; script importer_raster.sh ;;
    essai:raster)  jeu_essai raster ;;
    reel:bigdata)  script preparer_sedona.sh ;;      # archive déjà téléchargée ; régions Natural Earth en WKT
    essai:bigdata) script generer_essai_med.sh ;;    # archive synthétique : zone + 1 million de points du bassin
    *) erreur "jeu de données inconnu : ${JEU:-reel}:$1" ;;
  esac
}
jeu_essai() { info "tests/jeu_essai/$1.sql"; psql_db -1 -f - < "tests/jeu_essai/$1.sql"; }
relancer_si_actif() {   # relancer_si_actif <service> : prise en compte des nouveaux objets de la base
  if service_actif "$1"; then info "redémarrage de $1"; docker compose restart "$1" > /dev/null 2>&1; fi
}

# --- Étapes de chaque itération
etapes_it0() {
  sql 00_extensions.sql
}

etapes_it1() {
  sql 01_schema.sql
  donnees vecteur
  sql 02_transformer.sql
  sql 03_qualite.sql
}

# Les mesures avant / après index (analyses/mesures_index.sql) sont une étape à part : elles suppriment
# puis recréent les index, et R1 sans index peut durer plusieurs minutes sur les données réelles.
etapes_it2() {
  sql analyses/mesures.sql
  sql analyses/index_gist.sql
  sql analyses/f3_historique.sql
  sql analyses/f5_douars_v1.sql
}

etapes_it3() {
  donnees raster                  # grille commune de 100 m (gdalwarp -tap) puis raster2pgsql
  sql raster/pente_vegetation.sql
  sql raster/historique.sql
  sql raster/risque.sql
  sql raster/douars.sql
  sql raster/validation.sql       # sans 2022, mesure, puis retour à la carte finale
}

etapes_it4() {                    # profil bigdata démarré
  donnees bigdata
  script executer_sedona.sh "$(dossier_donnees)"
}

etapes_it5() {                    # le flux lui-même tourne à part : kafka/consommateur.py, scripts/tester_flux.sh
  sql temps_reel.sql
}

etapes_it6() {
  sql optimisation/structure.sql          # tailles, forêts simplifiées pour l'affichage
  sql optimisation/risque_polygones.sql   # carte de risque vectorisée et découpée
  sql optimisation/tuiles.sql             # fonctions MVT publiées par pg_tileserv
  relancer_si_actif tuiles                # pg_tileserv ne lit le catalogue des couches qu'au démarrage
  sql optimisation/partitions.sql         # mesure P1 : élagage des partitions
  sql optimisation/cluster.sql            # CLUSTER, puis R1 à R4 remesurées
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

exiger_base
base=${BASE:-$POSTGRES_DB}
if [ "$(BASE=postgres requete "SELECT count(*) FROM pg_database WHERE datname = '$base'")" != 1 ]; then
  info "création de la base $base"
  docker compose exec -T db createdb -U "$POSTGRES_USER" "$base"
fi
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
