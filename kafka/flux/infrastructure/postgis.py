"""Adaptateur PostGIS : l'enregistrement d'une détection et de ses alertes est une fonction SQL
(feuxsig.enregistrer_detection, sql/temps_reel.sql), partagée avec les contrôles en lot."""
from __future__ import annotations

import psycopg

from flux.domaine.detection import MessageDetection
from flux.domaine.erreurs import DetectionRejetee

ENREGISTRER = """
SELECT feuxsig.enregistrer_detection(
  %(acq_date)s::date, %(acq_time)s::int, %(satellite)s::text, %(instrument)s::text, %(confidence)s::text,
  %(frp)s::float8, %(daynight)s::text, %(latitude)s::float8, %(longitude)s::float8, %(produit_le)s::timestamptz)
"""

EMPRISE_ZONE = """
SELECT concat_ws(',', round(ST_XMin(b)::numeric, 4), round(ST_YMin(b)::numeric, 4),
                      round(ST_XMax(b)::numeric, 4), round(ST_YMax(b)::numeric, 4))
FROM (SELECT ST_Transform(geom, 4326)::box2d AS b FROM feuxsig.zone_etude) s
"""


class DepotPostgis:
    def __init__(self, connexion: psycopg.Connection) -> None:
        self._connexion = connexion

    @classmethod
    def connecter(cls, dsn: str) -> DepotPostgis:
        return cls(psycopg.connect(dsn, autocommit=True))

    def enregistrer(self, message: MessageDetection) -> int:
        d = message.detection
        parametres = {"acq_date": d.acq_date, "acq_time": d.acq_time, "satellite": d.satellite,
                      "instrument": d.instrument, "confidence": d.confidence, "frp": d.frp,
                      "daynight": d.daynight, "latitude": d.latitude, "longitude": d.longitude,
                      "produit_le": message.produit_le}
        try:
            with self._connexion.transaction():
                ligne = self._connexion.execute(ENREGISTRER, parametres).fetchone()
        except (psycopg.errors.DataError, psycopg.errors.IntegrityError) as erreur:
            raise DetectionRejetee(str(erreur).strip()) from erreur
        return int(ligne[0]) if ligne else 0

    def fermer(self) -> None:
        self._connexion.close()


def emprise_zone(dsn: str) -> str:
    """Emprise « ouest,sud,est,nord » de la zone d'étude, en degrés, pour l'API FIRMS."""
    with psycopg.connect(dsn) as connexion:
        ligne = connexion.execute(EMPRISE_ZONE).fetchone()
    if not ligne or not ligne[0]:
        raise RuntimeError("feuxsig.zone_etude est vide : construire la base (It1) ou définir FIRMS_EMPRISE")
    return ligne[0]
