"""F7 · Producteur Kafka des détections de feux · It5 · A

    python kafka/producteur.py api                       toutes les 15 min : API FIRMS sur l'emprise de la zone
    python kafka/producteur.py api --une-fois            un seul cycle
    python kafka/producteur.py rejeu donnees/rejeu_2022_07.csv [--acceleration 360]

Point d'entrée : il assemble les adaptateurs (FIRMS, CSV, Kafka) et les cas d'utilisation, rien de plus.
"""
from __future__ import annotations

import argparse
import logging
from pathlib import Path

from flux.application import PublierNouvellesDetections, RejouerDetections
from flux.infrastructure.configuration import charger_configuration
from flux.infrastructure.horloge import HorlogeSysteme
from flux.infrastructure.kafka import PublicateurKafka
from flux.infrastructure.postgis import emprise_zone
from flux.infrastructure.sources import SourceApiFirms, SourceCsv

journal = logging.getLogger("producteur")


def analyser_arguments(argv: list[str] | None = None) -> argparse.Namespace:
    parseur = argparse.ArgumentParser(description="Publie des détections FIRMS sur le topic Kafka.")
    modes = parseur.add_subparsers(dest="mode", required=True)
    api = modes.add_parser("api", help="interroge l'API FIRMS à intervalle régulier")
    api.add_argument("--periode-min", type=float, default=15, help="minutes entre deux cycles (15)")
    api.add_argument("--une-fois", action="store_true", help="un seul cycle puis arrêt")
    rejeu = modes.add_parser("rejeu", help="rejoue un fichier CSV de détections passées")
    rejeu.add_argument("fichier", type=Path)
    rejeu.add_argument("--acceleration", type=float, default=360, help="360 : 1 heure réelle = 10 secondes")
    return parseur.parse_args(argv)


def main(argv: list[str] | None = None) -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    args = analyser_arguments(argv)
    config = charger_configuration()
    horloge = HorlogeSysteme()
    publicateur = PublicateurKafka.connecter(config.kafka_bootstrap, config.topic)

    if args.mode == "rejeu":
        publiees = RejouerDetections(SourceCsv(args.fichier), publicateur, horloge, args.acceleration).executer()
        journal.info("rejeu terminé : %d détection(s) publiée(s) sur %s", publiees, config.topic)
        return

    emprise = config.firms_emprise or emprise_zone(config.dsn)
    journal.info("mode api, emprise %s, topic %s", emprise, config.topic)
    cas = PublierNouvellesDetections(SourceApiFirms(config.firms_map_key or "", emprise), publicateur, horloge)
    cas.tourner(periode_s=args.periode_min * 60, cycles=1 if args.une_fois else None)


if __name__ == "__main__":
    main()
