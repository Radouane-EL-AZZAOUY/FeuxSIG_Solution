"""Mode api : à chaque cycle, publier les détections que la source n'avait pas encore données."""
from __future__ import annotations

from datetime import date, timedelta

from flux.domaine.detection import CleDetection, MessageDetection
from flux.domaine.ports import Horloge, Publicateur, SourceDetections


class PublierNouvellesDetections:
    """Un cycle lit la source, écarte les détections déjà envoyées et publie les autres.

    L'API FIRMS renvoie les dernières 24 h à chaque appel : la mémoire des clés envoyées évite de
    republier les mêmes points. Elle oublie les clés plus anciennes que la fenêtre de l'API,
    pour ne pas grossir indéfiniment.
    """

    def __init__(self, source: SourceDetections, publicateur: Publicateur, horloge: Horloge,
                 fenetre_jours: int = 1, origine: str = "api") -> None:
        self._source = source
        self._publicateur = publicateur
        self._horloge = horloge
        self._fenetre = timedelta(days=fenetre_jours + 1)
        self._origine = origine
        self._envoyees: dict[CleDetection, date] = {}

    def executer(self) -> int:
        """Exécute un cycle ; renvoie le nombre de détections publiées."""
        publiees = 0
        for detection in self._source.lire():
            if detection.cle in self._envoyees:
                continue
            self._envoyees[detection.cle] = detection.acq_date
            self._publicateur.publier(MessageDetection(detection, self._origine, self._horloge.maintenant()))
            publiees += 1
        self._publicateur.vider()
        self._oublier_anciennes()
        return publiees

    def _oublier_anciennes(self) -> None:
        limite = self._horloge.maintenant().date() - self._fenetre
        self._envoyees = {cle: jour for cle, jour in self._envoyees.items() if jour >= limite}

    def tourner(self, periode_s: float, cycles: int | None = None) -> None:
        """Répète les cycles toutes les periode_s secondes (indéfiniment si cycles vaut None)."""
        fait = 0
        while cycles is None or fait < cycles:
            self.executer()
            fait += 1
            if cycles is None or fait < cycles:
                self._horloge.attendre(periode_s)
