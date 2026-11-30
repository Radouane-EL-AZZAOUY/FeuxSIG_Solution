"""Mode rejeu : renvoyer des détections passées en respectant leurs écarts de temps, accélérés."""
from __future__ import annotations

from flux.domaine.detection import MessageDetection
from flux.domaine.ports import Horloge, Publicateur, SourceDetections


class RejouerDetections:
    """Rejoue une période (juillet 2022 pour la démonstration hors saison des feux).

    Avec acceleration = 360, une heure réelle dure 10 secondes : un mois se rejoue en un peu plus de 2 heures.
    """

    def __init__(self, source: SourceDetections, publicateur: Publicateur, horloge: Horloge,
                 acceleration: float = 360) -> None:
        if acceleration <= 0:
            raise ValueError("l'accélération doit être positive")
        self._source = source
        self._publicateur = publicateur
        self._horloge = horloge
        self._acceleration = acceleration

    def executer(self) -> int:
        """Rejoue toute la source ; renvoie le nombre de détections publiées."""
        publiees = 0
        precedent = None
        for detection in sorted(self._source.lire(), key=lambda d: d.instant):
            if precedent is not None:
                ecart_s = (detection.instant - precedent).total_seconds() / self._acceleration
                if ecart_s > 0:
                    self._horloge.attendre(ecart_s)
            precedent = detection.instant
            self._publicateur.publier(MessageDetection(detection, "rejeu", self._horloge.maintenant()))
            publiees += 1
        self._publicateur.vider()
        return publiees
