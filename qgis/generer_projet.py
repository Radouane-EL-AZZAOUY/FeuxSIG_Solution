"""F6 · Génère le projet QGIS qgis/feuxsig.qgz et les styles qgis/styles/*.qml · It6 · B

Lancé par scripts/generer_qgis.sh avec le Python de QGIS (python-qgis-ltr.bat sous Windows).
Les couches désignent la base par le service PostgreSQL « feuxsig » : aucun mot de passe dans le projet,
chaque poste a son propre fichier de service (scripts/configurer_service_pg.sh).
"""
from __future__ import annotations

import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

from qgis.core import (Qgis, QgsApplication, QgsCategorizedSymbolRenderer, QgsCoordinateReferenceSystem,
                       QgsFillSymbol, QgsGraduatedSymbolRenderer, QgsLineSymbol, QgsMapLayer, QgsMarkerSymbol,
                       QgsPalettedRasterRenderer, QgsProject, QgsRasterLayer, QgsRendererCategory,
                       QgsRendererRange, QgsSingleSymbolRenderer, QgsVectorLayer)
from qgis.PyQt.QtGui import QColor

SERVICE = "feuxsig"
DOSSIER = Path(__file__).resolve().parent
RISQUE = [(1, "#fee5d9", "1 · faible"), (2, "#fcae91", "2 · moyen"), (3, "#fb6a4a", "3 · élevé"),
          (4, "#cb181d", "4 · critique")]


# --- Fabriques de rendus (une par forme de style, réutilisées par plusieurs couches)

def remplissage(couleur: str, contour: str = "#555555", opacite: float = 1.0) -> Callable[[QgsMapLayer], None]:
    def appliquer(couche: QgsVectorLayer) -> None:
        symbole = QgsFillSymbol.createSimple({"color": couleur, "outline_color": contour, "outline_width": "0.2"})
        symbole.setOpacity(opacite)
        couche.setRenderer(QgsSingleSymbolRenderer(symbole))
    return appliquer


def trait(couleur: str, epaisseur: float = 0.4) -> Callable[[QgsMapLayer], None]:
    def appliquer(couche: QgsVectorLayer) -> None:
        couche.setRenderer(QgsSingleSymbolRenderer(
            QgsLineSymbol.createSimple({"color": couleur, "width": str(epaisseur)})))
    return appliquer


def point(couleur: str, taille: float = 2.4, forme: str = "circle") -> Callable[[QgsMapLayer], None]:
    def appliquer(couche: QgsVectorLayer) -> None:
        couche.setRenderer(QgsSingleSymbolRenderer(
            QgsMarkerSymbol.createSimple({"name": forme, "color": couleur, "size": str(taille),
                                          "outline_color": "#ffffff"})))
    return appliquer


def points_par_classe(champ: str) -> Callable[[QgsMapLayer], None]:
    def appliquer(couche: QgsVectorLayer) -> None:
        categories = [QgsRendererCategory(v, QgsMarkerSymbol.createSimple(
            {"color": c, "size": "2.6", "outline_color": "#222222"}), libelle) for v, c, libelle in RISQUE]
        couche.setRenderer(QgsCategorizedSymbolRenderer(champ, categories))
    return appliquer


def points_par_distance(champ: str) -> Callable[[QgsMapLayer], None]:
    bornes = [(0, 2000, "#1a9850", "moins de 2 km"), (2000, 5000, "#91cf60", "2 à 5 km"),
              (5000, 10000, "#fee08b", "5 à 10 km"), (10000, 20000, "#fc8d59", "10 à 20 km"),
              (20000, 1e9, "#d73027", "plus de 20 km")]

    def appliquer(couche: QgsVectorLayer) -> None:
        plages = [QgsRendererRange(bas, haut, QgsMarkerSymbol.createSimple(
            {"color": c, "size": "2.4", "outline_color": "#333333"}), libelle) for bas, haut, c, libelle in bornes]
        couche.setRenderer(QgsGraduatedSymbolRenderer(champ, plages))
    return appliquer


def raster_par_classe(couche: QgsRasterLayer) -> None:
    classes = [QgsPalettedRasterRenderer.Class(v, QColor(c), libelle) for v, c, libelle in RISQUE]
    couche.setRenderer(QgsPalettedRasterRenderer(couche.dataProvider(), 1, classes))
    couche.setOpacity(0.6)


# --- Couches du projet (données déclarées, assemblées par une seule boucle)

@dataclass
class Couche:
    nom: str
    schema: str
    table: str
    style: Callable[[QgsMapLayer], None]
    cle: str | None = None          # obligatoire pour une vue
    raster: bool = False
    rafraichir_s: int | None = None
    fichier_style: str = field(default="")


COUCHES = [  # de haut en bas dans la légende
    Couche("Alertes (24 h)", "analyses", "alertes_actives", point("#d7301f", 5), cle='"id_feu","id_douar"',
           rafraichir_s=30,
           fichier_style="alertes"),
    Couche("Douars · priorité", "analyses", "douars_prioritaires", points_par_classe("classe_risque"),
           cle="id_douar", fichier_style="douars_priorite"),
    Couche("Douars · distance à la caserne", "analyses", "douars_carte", points_par_distance("dist_caserne_m"),
           cle="id_douar", fichier_style="douars_distance"),
    Couche("Casernes", "feuxsig", "caserne", point("#1f78b4", 4, "square"), fichier_style="casernes"),
    Couche("Routes", "feuxsig", "route", trait("#7f7f7f", 0.3), fichier_style="routes"),
    Couche("Plans d'eau", "feuxsig", "plan_eau", remplissage("#a6cee3", "#1f78b4"), fichier_style="plans_eau"),
    Couche("Zones détectées", "analyses", "zones_detectees", remplissage("#ff7f00", "#b15928", 0.5),
           cle="annee", fichier_style="zones_detectees"),
    Couche("Forêts", "analyses", "foret_affichage", remplissage("#33a02c", "#1b5e20", 0.6), cle="id_foret",
           fichier_style="forets"),
    Couche("Carte de risque", "analyses", "risque", raster_par_classe, raster=True, fichier_style="risque"),
    Couche("Communes", "feuxsig", "commune", remplissage("#00000000", "#6a3d9a"), fichier_style="communes"),
    Couche("Zone d'étude", "feuxsig", "zone_etude", remplissage("#00000000", "#000000"), fichier_style="zone_etude"),
]


def source(c: Couche) -> str:
    colonne = "rast" if c.raster else "geom"
    cle = f" key='{c.cle}'" if c.cle else ""
    return f"service='{SERVICE}' srid=32629{cle} table=\"{c.schema}\".\"{c.table}\" ({colonne})"


def creer(c: Couche) -> QgsMapLayer:
    couche = (QgsRasterLayer(source(c), c.nom, "postgresraster") if c.raster
              else QgsVectorLayer(source(c), c.nom, "postgres"))
    if not couche.isValid():
        raise RuntimeError(f"couche invalide : {c.schema}.{c.table} (base construite ? service {SERVICE} ?)")
    c.style(couche)
    if c.rafraichir_s:
        couche.setAutoRefreshInterval(c.rafraichir_s * 1000)
        couche.setAutoRefreshMode(Qgis.AutoRefreshMode.ReloadData)
    return couche


def main() -> int:
    application = QgsApplication([], False)
    application.initQgis()
    projet = QgsProject.instance()
    projet.setCrs(QgsCoordinateReferenceSystem("EPSG:32629"))
    projet.setTitle("FeuxSIG")
    (DOSSIER / "styles").mkdir(exist_ok=True)

    racine = projet.layerTreeRoot()
    for c in COUCHES:
        couche = creer(c)
        projet.addMapLayer(couche, False)
        racine.addLayer(couche)
        couche.saveNamedStyle(str(DOSSIER / "styles" / f"{c.fichier_style}.qml"))
        print(f"  {c.nom} : {c.schema}.{c.table}")

    fond = QgsRasterLayer("type=xyz&url=https://tile.openstreetmap.org/{z}/{x}/{y}.png&zmin=0&zmax=19",
                          "OpenStreetMap", "wms")
    projet.addMapLayer(fond, False)
    racine.addLayer(fond)

    sortie = DOSSIER / "feuxsig.qgz"
    ok = projet.write(str(sortie))
    print(f"{'projet écrit' if ok else 'ÉCHEC de l écriture'} : {sortie}")
    application.exitQgis()
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
