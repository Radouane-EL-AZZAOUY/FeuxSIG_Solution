"""Cartes du rapport (T2.8, T3.11, It6) mises en page depuis qgis/feuxsig.qgz : titre, légende, échelle · B

Lancé par scripts/generer_qgis.sh après generer_projet.py, avec le même service PostgreSQL « feuxsig ».
Chaque carte est une liste de couches du projet (par leur nom) : ajouter une carte = ajouter une ligne.
Images écrites dans docs/rapport/images/.
"""
from __future__ import annotations

import sys
from pathlib import Path

from qgis.core import (QgsApplication, QgsFillSymbol, QgsInvertedPolygonRenderer, QgsLayoutExporter,
                       QgsLayoutItemLabel, QgsLayoutItemLegend, QgsLayoutItemMap, QgsLayoutItemScaleBar,
                       QgsLayoutPoint, QgsLayoutSize, QgsPrintLayout, QgsProject, QgsSingleSymbolRenderer,
                       QgsTextFormat, QgsUnitTypes)
from qgis.PyQt.QtGui import QFont

DOSSIER = Path(__file__).resolve().parent
IMAGES = DOSSIER.parent / "docs" / "rapport" / "images"

CARTES = [  # fichier, titre, couches de haut en bas
    ("carte_risque.png", "Risque d'incendie et douars prioritaires",
     ["Douars · priorité", "Casernes", "Zone d'étude", "Carte de risque"]),
    ("douars_distance_caserne.png", "Douars selon la distance à la caserne la plus proche",
     ["Douars · distance à la caserne", "Casernes", "Communes", "Zone d'étude"]),
    ("historique_feux.png", "Zones détectées par les satellites (2012-2025) et forêts",
     ["Zones détectées", "Forêts", "Routes", "Zone d'étude"]),
]


def exporter(projet: QgsProject, fichier: str, titre: str, noms: list[str]) -> None:
    couches = [projet.mapLayersByName(nom)[0] for nom in noms]
    mise_en_page = QgsPrintLayout(projet)
    mise_en_page.initializeDefaults()   # A4 paysage
    mise_en_page.setName(titre)

    carte = QgsLayoutItemMap(mise_en_page)
    carte.attemptMove(QgsLayoutPoint(8, 18, QgsUnitTypes.LayoutMillimeters))
    carte.attemptResize(QgsLayoutSize(205, 185, QgsUnitTypes.LayoutMillimeters))
    carte.setLayers(couches)
    carte.setCrs(projet.crs())
    carte.setExtent(projet.mapLayersByName("Zone d'étude")[0].extent())
    carte.setFrameEnabled(True)
    mise_en_page.addLayoutItem(carte)

    entete = QgsLayoutItemLabel(mise_en_page)
    entete.setText(f"FeuxSIG · {titre}")
    format_titre = QgsTextFormat()
    format_titre.setFont(QFont("Arial", 16, QFont.Bold))
    format_titre.setSize(16)
    entete.setTextFormat(format_titre)
    entete.adjustSizeToText()
    entete.attemptMove(QgsLayoutPoint(8, 6, QgsUnitTypes.LayoutMillimeters))
    mise_en_page.addLayoutItem(entete)

    legende = QgsLayoutItemLegend(mise_en_page)
    legende.setLinkedMap(carte)
    legende.setLegendFilterByMapEnabled(True)
    legende.setTitle("Légende")
    legende.attemptMove(QgsLayoutPoint(218, 18, QgsUnitTypes.LayoutMillimeters))
    mise_en_page.addLayoutItem(legende)

    echelle = QgsLayoutItemScaleBar(mise_en_page)
    echelle.setLinkedMap(carte)
    echelle.applyDefaultSize()
    echelle.setUnits(QgsUnitTypes.DistanceKilometers)
    echelle.setNumberOfSegments(2)
    echelle.setUnitsPerSegment(10)
    echelle.setUnitLabel("km")
    echelle.attemptMove(QgsLayoutPoint(218, 180, QgsUnitTypes.LayoutMillimeters))
    mise_en_page.addLayoutItem(echelle)

    reglages = QgsLayoutExporter.ImageExportSettings()
    reglages.dpi = 150
    reglages.exportMetadata = False      # pas de métadonnées GDAL dans le PNG (le pilote refuse la mise à jour)
    reglages.generateWorldFile = False
    resultat = QgsLayoutExporter(mise_en_page).exportToImage(str(IMAGES / fichier), reglages)
    if resultat != QgsLayoutExporter.Success:
        raise RuntimeError(f"échec de l'export de {fichier} (code {resultat})")
    print(f"  {fichier} : {titre}")


def main() -> int:
    application = QgsApplication([], False)
    application.initQgis()
    projet = QgsProject.instance()
    if not projet.read(str(DOSSIER / "feuxsig.qgz")):
        raise RuntimeError("qgis/feuxsig.qgz illisible : lancer d'abord qgis/generer_projet.py")
    IMAGES.mkdir(parents=True, exist_ok=True)
    # Masque blanc hors de la zone d'étude (polygone inversé), pour les images seulement : le projet n'est pas réécrit
    masque = QgsFillSymbol.createSimple({"color": "255,255,255,255", "outline_color": "0,0,0,255", "outline_width": "0.4"})
    projet.mapLayersByName("Zone d'étude")[0].setRenderer(QgsInvertedPolygonRenderer(QgsSingleSymbolRenderer(masque)))
    for fichier, titre, couches in CARTES:
        exporter(projet, fichier, titre, couches)
    application.exitQgis()
    return 0


if __name__ == "__main__":
    sys.exit(main())
