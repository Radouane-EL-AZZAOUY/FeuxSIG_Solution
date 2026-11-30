"""It4 · Big Data avec Sedona : chaîne complète, rejouable sans JupyterLab · A

    docker compose exec sedona python3 /opt/workspace/sedona/01_recurrence.py
    docker compose exec sedona python3 /opt/workspace/sedona/01_recurrence.py \
        --feux '/opt/workspace/donnees/essai/firms_med/*.csv' --regions /opt/workspace/donnees/essai/sedona/regions_med.csv

Écrit dans PostGIS : analyses.recurrence_1km_sedona, analyses.feux_region_annee, analyses.sedona_strategies,
analyses.sedona_reprojection. Le notebook 01_recurrence.ipynb déroule les mêmes fonctions pas à pas.
"""
from __future__ import annotations

import argparse

import feuxsig_sedona as fs


def main() -> None:
    parseur = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parseur.add_argument("--feux", default=fs.FEUX_MED)
    parseur.add_argument("--regions", default=fs.REGIONS_MED)
    parseur.add_argument("--partitions", type=int, default=64)
    args = parseur.parse_args()

    sedona = fs.contexte("feuxsig-it4")
    feux = fs.charger_feux(sedona, args.feux, args.partitions)
    detections = feux.count()
    print(f"T4.3  {detections} détections, {feux.rdd.getNumPartitions()} partitions")
    fs.charger_regions(sedona, args.regions)

    strategies = fs.comparer_strategies(sedona)
    for s in strategies:
        print(f"T4.5  {s.strategie:9s} {s.secondes:7.2f} s  total {s.total}  {s.operateur}")
    fs.ecrire_postgis(sedona.createDataFrame(
        [(s.strategie, s.secondes, s.total, s.operateur, detections, args.partitions) for s in strategies],
        "strategie string, secondes double, total long, operateur string, detections long, partitions int"),
        "analyses.sedona_strategies")

    wkt = fs.point_test(sedona)
    print(f"T4.6  point de test (-6.15, 35.19) → {wkt}")
    fs.ecrire_postgis(sedona.createDataFrame([(-6.15, 35.19, wkt)], "lon double, lat double, wkt string"),
                      "analyses.sedona_reprojection")

    fs.lire_zone(sedona)
    recurrence = fs.recurrence(sedona)
    fs.ecrire_postgis(recurrence, "analyses.recurrence_1km_sedona")
    fs.ecrire_postgis(sedona.sql(fs.JOINTURE.format(indice="")), "analyses.feux_region_annee")
    print(f"T4.7  {recurrence.count()} cellules écrites dans analyses.recurrence_1km_sedona")
    sedona.stop()


if __name__ == "__main__":
    main()
