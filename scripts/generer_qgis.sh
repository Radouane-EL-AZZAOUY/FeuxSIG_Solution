#!/usr/bin/env bash
# T6.7 · Génère qgis/feuxsig.qgz, qgis/styles/*.qml et les cartes du rapport (docs/rapport/images/) avec PyQGIS.
#   scripts/generer_qgis.sh                    à partir de la base du .env
#   BASE=feuxsig_essai scripts/generer_qgis.sh  à partir d'une autre base (même service, autre contenu)
# Le projet ne contient que le nom du service : il s'ouvre sur tout poste où scripts/configurer_service_pg.sh a tourné.
source "$(dirname "$0")/lib/commun.sh"
exiger_base

python_qgis=${QGIS_PYTHON:-}
if [ -z "$python_qgis" ]; then
  python_qgis=$(compgen -G '/c/Program Files/QGIS*/bin/python-qgis*.bat' | sort | tail -n 1 || true)
  [ -n "$python_qgis" ] || python_qgis=$(command -v python3 || true)
fi
[ -n "$python_qgis" ] || erreur "Python de QGIS introuvable : définir QGIS_PYTHON"

service=donnees/.pg_service_qgis.conf   # temporaire, hors Git (donnees/)
ecrire_service_pg "$service" "${BASE:-$POSTGRES_DB}"
PGSERVICEFILE=$(cygpath -w "$RACINE/$service" 2> /dev/null || echo "$RACINE/$service")
export PGSERVICEFILE
info "PyQGIS : $python_qgis"
"$python_qgis" qgis/generer_projet.py
info "cartes du rapport → docs/rapport/images/"
# QGIS tente de géoréférencer le PNG par GDAL, qui le refuse : message sans conséquence, filtré
"$python_qgis" qgis/exporter_cartes.py 2> >(grep -vE "PNG driver does not support update|to avoid being treated as NoData" >&2)
rm -f "$service"
