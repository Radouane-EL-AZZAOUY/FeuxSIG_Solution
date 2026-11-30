"""Erreurs du domaine : elles distinguent une donnée à écarter d'une panne à réessayer."""


class ErreurFlux(Exception):
    """Racine des erreurs du flux."""


class DetectionInvalide(ErreurFlux, ValueError):
    """Les champs reçus ne décrivent pas une détection valide (coordonnée, date ou heure impossible)."""


class MessageIllisible(ErreurFlux):
    """Le message Kafka ne respecte pas le format convenu (JSON, champs obligatoires)."""


class DetectionRejetee(ErreurFlux):
    """La base refuse la détection pour une raison qui ne changera pas en réessayant (contrainte, partition)."""
