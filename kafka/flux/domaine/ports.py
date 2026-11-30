"""Ports : ce dont les cas d'utilisation ont besoin, sans dire comment c'est fait.

Chaque port est petit (ségrégation des interfaces) ; l'infrastructure fournit les implémentations
et les tests des doublures en mémoire.
"""
from __future__ import annotations

from collections.abc import Iterable, Iterator
from datetime import datetime
from typing import Protocol

from flux.domaine.detection import Detection, MessageDetection


class SourceDetections(Protocol):
    """D'où viennent les détections : API FIRMS, fichier de rejeu…"""

    def lire(self) -> Iterable[Detection]: ...


class Publicateur(Protocol):
    """Où partent les messages : un topic Kafka."""

    def publier(self, message: MessageDetection) -> None: ...

    def vider(self) -> None:
        """Attend que tous les messages publiés soient acceptés."""


class Horloge(Protocol):
    def maintenant(self) -> datetime: ...

    def attendre(self, secondes: float) -> None: ...


class MessageRecu(Protocol):
    """Un message lu sur le topic, avant décodage."""

    @property
    def valeur(self) -> bytes: ...


class Abonnement(Protocol):
    """Lecture du topic avec validation explicite de la position (offset)."""

    def recevoir(self) -> Iterator[MessageRecu]: ...

    def valider(self, recu: MessageRecu) -> None: ...


class Decodeur(Protocol):
    def decoder(self, octets: bytes) -> MessageDetection:
        """Lève MessageIllisible si le format convenu n'est pas respecté."""


class DepotDetections(Protocol):
    def enregistrer(self, message: MessageDetection) -> int:
        """Enregistre la détection et ses alertes en une transaction ; renvoie le nombre d'alertes créées.

        Idempotent : une détection déjà connue ne crée rien. Lève DetectionRejetee pour une donnée refusée.
        """
