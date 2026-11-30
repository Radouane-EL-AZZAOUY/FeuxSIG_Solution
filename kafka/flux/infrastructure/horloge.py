"""Horloge réelle (les tests utilisent une horloge simulée)."""
from __future__ import annotations

import time
from datetime import datetime, timezone


class HorlogeSysteme:
    def maintenant(self) -> datetime:
        return datetime.now(timezone.utc)

    def attendre(self, secondes: float) -> None:
        time.sleep(secondes)
