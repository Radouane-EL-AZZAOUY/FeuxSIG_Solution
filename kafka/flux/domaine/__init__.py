"""Cœur du flux : la détection, le message qui la transporte, les erreurs et les ports."""
from flux.domaine.detection import Detection, MessageDetection
from flux.domaine.erreurs import DetectionInvalide, DetectionRejetee, MessageIllisible

__all__ = ["Detection", "MessageDetection", "DetectionInvalide", "DetectionRejetee", "MessageIllisible"]
