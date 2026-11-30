"""Doublures en mémoire des ports : les cas d'utilisation se testent sans Kafka, FIRMS ni PostGIS."""
from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone

from flux.domaine.detection import Detection, MessageDetection
from flux.domaine.erreurs import DetectionRejetee


def detection(acq_time: int = 1326, jour: str = "2022-07-14", lat: float = 35.10, lon: float = -6.05,
              satellite: str = "N") -> Detection:
    return Detection.depuis_champs({"latitude": lat, "longitude": lon, "acq_date": jour,
                                    "acq_time": acq_time, "satellite": satellite, "frp": "12.4"})


class SourceFixe:
    def __init__(self, *lots: Iterable[Detection]) -> None:
        self._lots = [list(lot) for lot in lots]
        self.lectures = 0

    def lire(self) -> list[Detection]:
        lot = self._lots[min(self.lectures, len(self._lots) - 1)]
        self.lectures += 1
        return lot


class PublicateurMemoire:
    def __init__(self) -> None:
        self.messages: list[MessageDetection] = []
        self.vidages = 0

    def publier(self, message: MessageDetection) -> None:
        self.messages.append(message)

    def vider(self) -> None:
        self.vidages += 1


class HorlogeSimulee:
    def __init__(self, depart: datetime = datetime(2026, 12, 10, 10, 0, tzinfo=timezone.utc)) -> None:
        self.instant = depart
        self.attentes: list[float] = []

    def maintenant(self) -> datetime:
        return self.instant

    def attendre(self, secondes: float) -> None:
        self.attentes.append(secondes)
        self.instant += timedelta(seconds=secondes)


@dataclass(frozen=True)
class Recu:
    valeur: bytes


@dataclass
class AbonnementMemoire:
    messages: list[bytes]
    valides: list[bytes] = field(default_factory=list)

    def recevoir(self) -> Iterator[Recu]:
        for octets in self.messages:
            yield Recu(octets)

    def valider(self, recu: Recu) -> None:
        self.valides.append(recu.valeur)


class DepotMemoire:
    """Dépôt idempotent comme feuxsig.enregistrer_detection : une clé déjà vue ne crée aucune alerte."""

    def __init__(self, alertes_par_detection: int = 2, refuser_apres: str | None = None,
                 panne: Exception | None = None) -> None:
        self.cles: set = set()
        self._alertes = alertes_par_detection
        self._refuser_apres = refuser_apres
        self._panne = panne

    def enregistrer(self, message: MessageDetection) -> int:
        if self._panne is not None:
            raise self._panne
        d = message.detection
        if self._refuser_apres and d.acq_date.isoformat() > self._refuser_apres:
            raise DetectionRejetee("aucune partition pour cette date")
        if d.cle in self.cles:
            return 0
        self.cles.add(d.cle)
        return self._alertes
