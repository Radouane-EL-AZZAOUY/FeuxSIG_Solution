"""Consommateur : chaque message devient un feu et ses alertes, en une transaction, puis l'offset est validé."""
from __future__ import annotations

import logging
from dataclasses import dataclass

from flux.domaine.erreurs import DetectionInvalide, DetectionRejetee, MessageIllisible
from flux.domaine.ports import Abonnement, Decodeur, DepotDetections

journal = logging.getLogger(__name__)


@dataclass
class Bilan:
    recus: int = 0
    enregistres: int = 0  # messages passés en base (détection nouvelle ou déjà connue)
    alertes: int = 0
    rejetes: int = 0


class ConsommerDetections:
    """Livraison « au moins une fois » de Kafka + dépôt idempotent = chaque détection une seule fois en base.

    - L'offset n'est validé qu'après la transaction : un arrêt brutal fait relire le message, jamais le perdre.
    - Une donnée illisible ou refusée par la base est journalisée puis validée, pour ne pas bloquer le topic.
    - Une panne (base injoignable…) remonte sans valider l'offset : le message sera relu au redémarrage.
    """

    def __init__(self, abonnement: Abonnement, decodeur: Decodeur, depot: DepotDetections) -> None:
        self._abonnement = abonnement
        self._decodeur = decodeur
        self._depot = depot

    def executer(self, max_messages: int | None = None) -> Bilan:
        bilan = Bilan()
        for recu in self._abonnement.recevoir():
            bilan.recus += 1
            try:
                message = self._decodeur.decoder(recu.valeur)
                bilan.alertes += self._depot.enregistrer(message)
                bilan.enregistres += 1
            except (MessageIllisible, DetectionInvalide, DetectionRejetee) as erreur:
                bilan.rejetes += 1
                journal.warning("message rejeté : %s", erreur)
            self._abonnement.valider(recu)
            if max_messages is not None and bilan.recus >= max_messages:
                break
        return bilan
