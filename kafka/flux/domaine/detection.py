"""Détection de feu et message qui la transporte : indépendants de Kafka, de FIRMS et de PostGIS."""
from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass
from datetime import date, datetime, time, timezone
from typing import Any

from flux.domaine.erreurs import DetectionInvalide

# Clé d'unicité : la même que la contrainte UNIQUE de feuxsig.feu (sql/01_schema.sql)
CleDetection = tuple[date, int, str, float, float]


def _texte(valeur: Any) -> str | None:
    texte = "" if valeur is None else str(valeur).strip()
    return texte or None


def _reel(valeur: Any) -> float | None:
    texte = _texte(valeur)
    return None if texte is None else float(texte)


@dataclass(frozen=True, slots=True)
class Detection:
    """Une détection satellitaire FIRMS : position en degrés (WGS 84), date et heure UTC."""

    latitude: float
    longitude: float
    acq_date: date
    acq_time: int  # hhmm en UTC, comme dans FIRMS : 1326 = 13 h 26, 49 = 0 h 49
    satellite: str
    instrument: str = "VIIRS"
    confidence: str | None = None
    frp: float | None = None
    daynight: str | None = None

    def __post_init__(self) -> None:
        if not (-90 <= self.latitude <= 90 and -180 <= self.longitude <= 180):
            raise DetectionInvalide(f"coordonnées hors limites : {self.latitude}, {self.longitude}")
        heures, minutes = divmod(self.acq_time, 100)
        if not (0 <= heures < 24 and 0 <= minutes < 60):
            raise DetectionInvalide(f"heure FIRMS impossible : {self.acq_time}")
        if not self.satellite:
            raise DetectionInvalide("satellite manquant")

    @property
    def cle(self) -> CleDetection:
        """Identité d'une détection : deux détections de même clé sont la même observation."""
        return (self.acq_date, self.acq_time, self.satellite, self.latitude, self.longitude)

    @property
    def instant(self) -> datetime:
        heures, minutes = divmod(self.acq_time, 100)
        return datetime.combine(self.acq_date, time(heures, minutes), tzinfo=timezone.utc)

    @classmethod
    def depuis_champs(cls, champs: Mapping[str, Any]) -> Detection:
        """Construit une détection à partir des champs FIRMS, en texte ou en nombres.

        Même vocabulaire pour les trois entrées : CSV de l'API, fichier de rejeu et message Kafka.
        """
        try:
            return cls(
                latitude=float(champs["latitude"]),
                longitude=float(champs["longitude"]),
                acq_date=date.fromisoformat(str(champs["acq_date"]).strip()),
                acq_time=int(str(champs["acq_time"]).strip()),
                satellite=str(champs["satellite"]).strip(),
                instrument=_texte(champs.get("instrument")) or "VIIRS",
                confidence=_texte(champs.get("confidence")),
                frp=_reel(champs.get("frp")),
                daynight=_texte(champs.get("daynight")),
            )
        except (KeyError, TypeError, ValueError) as erreur:
            if isinstance(erreur, DetectionInvalide):
                raise
            raise DetectionInvalide(f"champ manquant ou illisible : {erreur}") from erreur

    def vers_champs(self) -> dict[str, Any]:
        """Champs FIRMS du message (format T5.1) : coordonnées en nombres, le reste en texte."""
        return {
            "latitude": self.latitude,
            "longitude": self.longitude,
            "acq_date": self.acq_date.isoformat(),
            "acq_time": f"{self.acq_time:04d}",
            "satellite": self.satellite,
            "instrument": self.instrument,
            "confidence": self.confidence or "",
            "frp": "" if self.frp is None else str(self.frp),
            "daynight": self.daynight or "",
        }


@dataclass(frozen=True, slots=True)
class MessageDetection:
    """Une détection en transit dans le flux, avec son origine et son heure de production (latence)."""

    detection: Detection
    source: str  # 'api' ou 'rejeu'
    produit_le: datetime  # UTC

    @property
    def cle_partition(self) -> str:
        """Clé Kafka convenue en T5.1 : la date d'acquisition (une journée reste dans une partition)."""
        return self.detection.acq_date.isoformat()
