"""Configuration lue dans le même .env que Docker Compose et les scripts (une seule source des réglages).

Les variables d'environnement l'emportent sur le fichier, ce qui permet de surcharger un réglage
le temps d'une commande.
"""
from __future__ import annotations

import os
from collections.abc import Mapping
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import quote

RACINE = Path(__file__).resolve().parents[3]


def lire_env(chemin: Path) -> dict[str, str]:
    """Lit un fichier KEY=VALUE : commentaires, lignes vides, guillemets et fins de ligne Windows tolérés."""
    valeurs: dict[str, str] = {}
    if not chemin.exists():
        return valeurs
    for ligne in chemin.read_text(encoding="utf-8").splitlines():
        ligne = ligne.strip()
        if not ligne or ligne.startswith("#") or "=" not in ligne:
            continue
        cle, valeur = (morceau.strip() for morceau in ligne.split("=", 1))
        if len(valeur) >= 2 and valeur[0] == valeur[-1] and valeur[0] in "\"'":
            valeur = valeur[1:-1]
        valeurs[cle] = valeur
    return valeurs


@dataclass(frozen=True)
class Configuration:
    kafka_bootstrap: str
    topic: str
    base_hote: str
    base_port: int
    base_nom: str
    base_utilisateur: str
    base_mot_de_passe: str
    firms_map_key: str | None
    firms_emprise: str | None  # « ouest,sud,est,nord » ; vide : calculée depuis feuxsig.zone_etude

    @property
    def dsn(self) -> str:
        return (f"postgresql://{quote(self.base_utilisateur)}:{quote(self.base_mot_de_passe)}"
                f"@{self.base_hote}:{self.base_port}/{quote(self.base_nom)}")


def charger_configuration(fichier: Path = RACINE / ".env",
                          environnement: Mapping[str, str] = os.environ) -> Configuration:
    valeurs = {**lire_env(fichier), **environnement}

    def lire(cle: str, defaut: str = "") -> str:
        return valeurs.get(cle, defaut) or defaut

    return Configuration(
        kafka_bootstrap=lire("KAFKA_BOOTSTRAP", "localhost:9092"),
        topic=lire("KAFKA_TOPIC", "detections_feux"),
        base_hote=lire("POSTGRES_HOST", "localhost"),
        base_port=int(lire("POSTGRES_PORT", "5432")),
        base_nom=lire("POSTGRES_DB", "feuxsig"),
        base_utilisateur=lire("POSTGRES_USER", "feuxsig"),
        base_mot_de_passe=lire("POSTGRES_PASSWORD"),
        firms_map_key=lire("FIRMS_MAP_KEY") or None,
        firms_emprise=lire("FIRMS_EMPRISE") or None,
    )
