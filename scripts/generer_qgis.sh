#!/usr/bin/env bash
# T6.7 · Génère qgis/feuxsig.qgz, qgis/styles/*.qml et les cartes du rapport (docs/rapport/images/) avec PyQGIS.
#   scripts/generer_qgis.sh                    à partir de la base du .env
#   BASE=feuxsig_essai scripts/generer_qgis.sh  à partir d'une autre base (même service, autre contenu)
# Le projet ne contient que le nom du service : il s'ouvre sur tout poste où scripts/configurer_service_pg.sh a tourné.
source "$(dirname "$0")/lib/commun.sh"
exiger_base

info "PyQGIS : $(python_qgis)"
pyqgis qgis/generer_projet.py
info "cartes du rapport → docs/rapport/images/"
# QGIS tente de géoréférencer le PNG par GDAL, qui le refuse : message sans conséquence, filtré
pyqgis qgis/exporter_cartes.py 2> >(grep -vE "PNG driver does not support update|to avoid being treated as NoData" >&2)
