"""F7 · Consommateur Kafka : détection → feu + alertes des douars à moins de 2 km · It5 · A

    python kafka/consommateur.py                          tourne jusqu'à Ctrl+C
    python kafka/consommateur.py --arret-si-inactif 30    s'arrête après 30 s sans message (tests, démo)

Point d'entrée : il assemble les adaptateurs (Kafka, JSON, PostGIS) et le cas d'utilisation.
"""
from __future__ import annotations

import argparse
import logging

from flux.application import ConsommerDetections
from flux.infrastructure.codec_json import CodecJson
from flux.infrastructure.configuration import charger_configuration
from flux.infrastructure.kafka import AbonnementKafka
from flux.infrastructure.postgis import DepotPostgis

journal = logging.getLogger("consommateur")


def main(argv: list[str] | None = None) -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    parseur = argparse.ArgumentParser(description="Enregistre les détections du topic et crée les alertes.")
    parseur.add_argument("--arret-si-inactif", type=float, metavar="SECONDES",
                         help="s'arrêter après ce délai sans message")
    parseur.add_argument("--max-messages", type=int, help="s'arrêter après ce nombre de messages")
    args = parseur.parse_args(argv)

    config = charger_configuration()
    abonnement = AbonnementKafka.connecter(config.kafka_bootstrap, config.topic,
                                           arret_si_inactif_s=args.arret_si_inactif)
    depot = DepotPostgis.connecter(config.dsn)
    try:
        bilan = ConsommerDetections(abonnement, CodecJson(), depot).executer(args.max_messages)
        journal.info("arrêt : %d reçu(s), %d en base, %d alerte(s), %d rejeté(s)",
                     bilan.recus, bilan.enregistres, bilan.alertes, bilan.rejetes)
    except KeyboardInterrupt:
        journal.info("arrêt demandé")
    finally:
        abonnement.fermer()
        depot.fermer()


if __name__ == "__main__":
    main()
