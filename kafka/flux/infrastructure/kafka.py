"""Adaptateurs Kafka (confluent-kafka) : publication et abonnement avec validation manuelle de l'offset."""
from __future__ import annotations

import logging
import time
from collections.abc import Iterator
from dataclasses import dataclass
from typing import Any

from confluent_kafka import Consumer, KafkaError, Message, Producer

from flux.domaine.detection import MessageDetection
from flux.infrastructure.codec_json import CodecJson

journal = logging.getLogger(__name__)


class PublicateurKafka:
    def __init__(self, producteur: Producer, topic: str, codec: CodecJson) -> None:
        self._producteur = producteur
        self._topic = topic
        self._codec = codec

    @classmethod
    def connecter(cls, bootstrap: str, topic: str) -> PublicateurKafka:
        return cls(Producer({"bootstrap.servers": bootstrap, "enable.idempotence": True}), topic, CodecJson())

    def publier(self, message: MessageDetection) -> None:
        self._producteur.produce(self._topic, key=message.cle_partition, value=self._codec.encoder(message),
                                 on_delivery=self._apres_livraison)
        self._producteur.poll(0)  # sert les rappels de livraison sans bloquer

    def vider(self) -> None:
        restants = self._producteur.flush(30)
        if restants:
            raise RuntimeError(f"{restants} message(s) non livrés à Kafka")

    @staticmethod
    def _apres_livraison(erreur: KafkaError | None, message: Message) -> None:
        if erreur is not None:
            journal.error("livraison impossible : %s", erreur)


@dataclass(frozen=True)
class RecuKafka:
    valeur: bytes
    brut: Any  # confluent_kafka.Message, nécessaire à la validation de l'offset


class AbonnementKafka:
    """Lit le topic ; s'arrête après arret_si_inactif_s secondes sans message (None : jamais)."""

    def __init__(self, consommateur: Consumer, topic: str, attente_s: float = 1.0,
                 arret_si_inactif_s: float | None = None) -> None:
        self._consommateur = consommateur
        self._attente_s = attente_s
        self._arret_si_inactif_s = arret_si_inactif_s
        self._consommateur.subscribe([topic])

    @classmethod
    def connecter(cls, bootstrap: str, topic: str, groupe: str = "feuxsig-alertes",
                  arret_si_inactif_s: float | None = None) -> AbonnementKafka:
        consommateur = Consumer({"bootstrap.servers": bootstrap, "group.id": groupe,
                                 "enable.auto.commit": False, "auto.offset.reset": "earliest",
                                 # un consommateur tombé libère ses partitions en 10 s (45 s par défaut)
                                 "session.timeout.ms": 10000, "heartbeat.interval.ms": 3000})
        return cls(consommateur, topic, arret_si_inactif_s=arret_si_inactif_s)

    def recevoir(self) -> Iterator[RecuKafka]:
        dernier = time.monotonic()
        while True:
            message = self._consommateur.poll(self._attente_s)
            if message is None:
                if self._arret_si_inactif_s is not None and time.monotonic() - dernier > self._arret_si_inactif_s:
                    return
                continue
            if message.error():
                journal.warning("erreur Kafka : %s", message.error())
                continue
            dernier = time.monotonic()
            yield RecuKafka(message.value() or b"", message)

    def valider(self, recu: RecuKafka) -> None:
        self._consommateur.commit(message=recu.brut, asynchronous=False)

    def fermer(self) -> None:
        self._consommateur.close()
