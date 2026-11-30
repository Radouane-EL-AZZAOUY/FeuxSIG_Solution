"""Sources de détections : fichier CSV (rejeu) et API FIRMS « area » (temps quasi réel).

Les deux lisent le même CSV FIRMS avec la même fonction : seule l'origine du texte change.
"""
from __future__ import annotations

import csv
import io
import logging
from collections.abc import Iterable, Iterator
from pathlib import Path

import requests

from flux.domaine.detection import Detection
from flux.domaine.erreurs import DetectionInvalide

journal = logging.getLogger(__name__)


def detections_csv(lignes: Iterable[str]) -> Iterator[Detection]:
    """Détections d'un CSV FIRMS ; une ligne illisible est journalisée et sautée."""
    for numero, champs in enumerate(csv.DictReader(lignes), start=2):
        try:
            yield Detection.depuis_champs(champs)
        except DetectionInvalide as erreur:
            journal.warning("ligne %d ignorée : %s", numero, erreur)


class SourceCsv:
    """Fichier exporté par scripts/exporter_rejeu.sh (une période passée de la zone)."""

    def __init__(self, chemin: Path) -> None:
        self._chemin = Path(chemin)

    def lire(self) -> Iterator[Detection]:
        with self._chemin.open(encoding="utf-8", newline="") as fichier:
            yield from detections_csv(fichier)


class SourceApiFirms:
    """API FIRMS « area » : détections des derniers jours dans une emprise « ouest,sud,est,nord ».

    Quota : 5 000 transactions par 10 minutes ; deux produits toutes les 15 minutes en restent très loin.
    Documentation : https://firms.modaps.eosdis.nasa.gov/api/area/csv
    """

    URL = "https://firms.modaps.eosdis.nasa.gov/api/area/csv/{cle}/{produit}/{emprise}/{jours}"
    PRODUITS = ("VIIRS_SNPP_NRT", "VIIRS_NOAA20_NRT")

    def __init__(self, cle: str, emprise: str, produits: Iterable[str] = PRODUITS, jours: int = 1,
                 session: requests.Session | None = None, delai_s: float = 60) -> None:
        if not cle:
            raise ValueError("FIRMS_MAP_KEY manquant dans .env")
        self._cle = cle
        self._emprise = emprise
        self._produits = tuple(produits)
        self._jours = jours
        self._session = session or requests.Session()
        self._delai_s = delai_s

    def lire(self) -> Iterator[Detection]:
        for produit in self._produits:
            url = self.URL.format(cle=self._cle, produit=produit, emprise=self._emprise, jours=self._jours)
            reponse = self._session.get(url, timeout=self._delai_s)
            reponse.raise_for_status()
            texte = reponse.text
            if not texte.startswith("latitude"):  # FIRMS répond en texte brut en cas d'erreur (clé, quota)
                raise RuntimeError(f"réponse FIRMS inattendue pour {produit} : {texte[:200]}")
            yield from detections_csv(io.StringIO(texte))
