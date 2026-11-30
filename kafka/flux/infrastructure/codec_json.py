"""Format des messages du topic (T5.1) : JSON, coordonnées en 4326, heures en UTC comme dans FIRMS.

    {"latitude": 35.10, "longitude": -6.05, "acq_date": "2022-07-14", "acq_time": "1326",
     "satellite": "N", "instrument": "VIIRS", "confidence": "n", "frp": "12.4",
     "daynight": "D", "source": "rejeu", "produit_le": "2026-12-10T10:15:03Z"}
"""
from __future__ import annotations

import json
from datetime import datetime, timezone

from flux.domaine.detection import Detection, MessageDetection
from flux.domaine.erreurs import DetectionInvalide, MessageIllisible

FORMAT_HEURE = "%Y-%m-%dT%H:%M:%SZ"


class CodecJson:
    def encoder(self, message: MessageDetection) -> bytes:
        champs = message.detection.vers_champs()
        champs["source"] = message.source
        champs["produit_le"] = message.produit_le.astimezone(timezone.utc).strftime(FORMAT_HEURE)
        return json.dumps(champs, ensure_ascii=False).encode("utf-8")

    def decoder(self, octets: bytes) -> MessageDetection:
        try:
            champs = json.loads(octets)
            produit_le = datetime.strptime(champs["produit_le"], FORMAT_HEURE).replace(tzinfo=timezone.utc)
            return MessageDetection(Detection.depuis_champs(champs), str(champs.get("source", "")), produit_le)
        except (DetectionInvalide, ValueError, KeyError, TypeError) as erreur:
            raise MessageIllisible(f"{erreur} — message : {octets[:200]!r}") from erreur
