"""Flux temps réel FeuxSIG (It5), organisé en architecture propre.

    domaine/         entités et ports (interfaces) : aucune dépendance technique
    application/     cas d'utilisation : publier, rejouer, consommer ; ne dépendent que du domaine
    infrastructure/  adaptateurs : FIRMS, CSV, Kafka, PostGIS, JSON, configuration, horloge

Les dépendances vont toujours vers le domaine ; seuls les points d'entrée (kafka/producteur.py,
kafka/consommateur.py) assemblent les adaptateurs concrets.
"""
