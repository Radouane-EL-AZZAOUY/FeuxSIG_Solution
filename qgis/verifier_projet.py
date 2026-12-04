"""It6 · Ouvre qgis/feuxsig.qgz comme le ferait QGIS sur un autre poste et vérifie que chaque couche s'affiche · B

Lancé par scripts/tester_projet_qgis.sh (base restaurée) ou par le contrôle It6 (base courante), avec le service
PostgreSQL « feuxsig » fourni par pyqgis (scripts/lib/commun.sh). Code de sortie 1 si une couche est invalide ou vide.
Les alertes peuvent être vides (aucune détection dans les dernières 24 h) ; le fond OpenStreetMap n'est pas vérifié.
"""
from __future__ import annotations

import sys
from pathlib import Path

from qgis.core import QgsApplication, QgsProject, QgsRasterLayer, QgsVectorLayer

PEUVENT_ETRE_VIDES = {"Alertes (24 h)"}
NON_VERIFIEES = {"OpenStreetMap"}   # tuiles XYZ en ligne


def main() -> int:
    application = QgsApplication([], False)
    application.initQgis()
    projet = QgsProject.instance()
    if not projet.read(str(Path(__file__).resolve().parent / "feuxsig.qgz")):
        print("projet illisible : qgis/feuxsig.qgz")
        return 1
    echecs = 0
    for couche in projet.mapLayers().values():
        if couche.name() in NON_VERIFIEES:
            continue
        if not couche.isValid():
            etat, ok = "INVALIDE (table absente ou service mal configuré)", False
        elif isinstance(couche, QgsVectorLayer):
            n = couche.featureCount()
            etat, ok = f"{n} entités", n > 0 or couche.name() in PEUVENT_ETRE_VIDES
        elif isinstance(couche, QgsRasterLayer):
            etat, ok = f"raster {couche.width()} × {couche.height()} pixels", couche.width() > 0
        else:
            etat, ok = "type inattendu", False
        echecs += not ok
        print(f"  {'OK   ' if ok else 'ECHEC'} {couche.name()} : {etat}")
    application.exitQgis()
    return 1 if echecs else 0


if __name__ == "__main__":
    sys.exit(main())
