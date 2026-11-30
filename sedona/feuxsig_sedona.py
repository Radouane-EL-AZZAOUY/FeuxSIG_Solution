"""Briques Sedona de It4, partagées par le notebook 01_recurrence.ipynb et le script 01_recurrence.py.

Chaque étape est une fonction : le notebook les montre une à une, le script les enchaîne (rejouable).
Connexion à PostGIS par JDBC avec les variables PG* du service (docker-compose.yml, ancre connexion-pg).
"""
from __future__ import annotations

import os
import time
from dataclasses import dataclass

from pyspark.sql import DataFrame
from sedona.spark import SedonaContext

PILOTE_JDBC = "org.postgresql:postgresql:42.7.4"   # absent de l'image : téléchargé une fois (volume ivy)
DONNEES = "/opt/workspace/donnees"
FEUX_MED = f"{DONNEES}/firms_med/*.csv"
REGIONS_MED = f"{DONNEES}/sedona/regions_med.csv"
SEUILS_DIFFUSION = ("spark.sql.autoBroadcastJoinThreshold", "sedona.join.autoBroadcastJoinThreshold")

JOINTURE = """
  SELECT {indice} r.pays, r.region, f.annee, count(*) AS nb_detections
  FROM regions r JOIN feux f ON ST_Contains(r.geom, f.geom)
  GROUP BY r.pays, r.region, f.annee"""


def contexte(nom: str = "feuxsig") -> SedonaContext:
    configuration = (SedonaContext.builder().appName(nom)
                     .config("spark.jars.packages", PILOTE_JDBC)
                     .config("spark.jars.ivy", "/opt/ivy")          # volume sedona-ivy : téléchargé une fois
                     .config("spark.sql.shuffle.partitions", "64"))
    return SedonaContext.create(configuration.getOrCreate())


def jdbc() -> tuple[str, dict[str, str]]:
    url = f"jdbc:postgresql://{os.environ.get('PGHOST', 'db')}:{os.environ.get('PGPORT', '5432')}/{os.environ['PGDATABASE']}"
    return url, {"user": os.environ["PGUSER"], "password": os.environ["PGPASSWORD"], "driver": "org.postgresql.Driver"}


def lire_postgis(sedona, requete: str) -> DataFrame:
    url, proprietes = jdbc()
    return sedona.read.jdbc(url, f"({requete}) AS q", properties=proprietes)


def ecrire_postgis(df: DataFrame, table: str) -> None:
    url, proprietes = jdbc()
    df.write.jdbc(url, table, mode="overwrite", properties=proprietes)


# --- T4.3 : chargement

def charger_feux(sedona, motif: str = FEUX_MED, partitions: int = 64) -> DataFrame:
    """Détections VIIRS en DataFrame (géométrie ST_Point en degrés, année, satellite), mises en cache."""
    (sedona.read.option("header", True).option("inferSchema", True).csv(motif)
     .createOrReplaceTempView("firms_csv"))
    feux = sedona.sql("""
        SELECT ST_Point(CAST(longitude AS DOUBLE), CAST(latitude AS DOUBLE)) AS geom,
               year(to_date(CAST(acq_date AS STRING))) AS annee, CAST(satellite AS STRING) AS satellite
        FROM firms_csv""").repartition(partitions).cache()
    feux.createOrReplaceTempView("feux")
    return feux


def charger_regions(sedona, chemin: str = REGIONS_MED) -> DataFrame:
    regions = (sedona.read.option("header", True).csv(chemin)
               .selectExpr("ST_GeomFromWKT(WKT) AS geom", "name AS region", "admin AS pays"))
    regions.createOrReplaceTempView("regions")
    return regions


# --- T4.4, T4.5 : jointure spatiale et trois stratégies

def chrono(sedona, requete: str, fois: int = 2) -> tuple[float, list]:
    """Exécute la requête fois fois ; renvoie la durée de la dernière (cache chaud) et ses lignes."""
    lignes: list = []
    duree = 0.0
    for _ in range(fois):
        debut = time.time()
        lignes = sedona.sql(requete).collect()
        duree = time.time() - debut
    return round(duree, 2), lignes


def operateur_jointure(sedona, requete: str) -> str:
    plan = sedona.sql(requete)._jdf.queryExecution().executedPlan().toString()
    for operateur in ("BroadcastIndexJoin", "RangeJoin", "DistanceJoin", "BroadcastNestedLoopJoin"):
        if operateur in plan:
            return operateur
    return "inconnu"


@dataclass
class Strategie:
    strategie: str
    secondes: float
    total: int
    operateur: str


def comparer_strategies(sedona) -> list[Strategie]:
    """Même jointure : diffusion des régions, puis partitionnement spatial KDB-Tree et Quad-Tree."""
    resultats = []
    diffusion = JOINTURE.format(indice="/*+ BROADCAST(r) */")
    duree, lignes = chrono(sedona, diffusion)
    resultats.append(Strategie("diffusion", duree, sum(l.nb_detections for l in lignes),
                               operateur_jointure(sedona, diffusion)))
    for seuil in SEUILS_DIFFUSION:
        sedona.conf.set(seuil, "-1")                      # interdire la diffusion automatique
    try:
        for grille in ("kdbtree", "quadtree"):
            sedona.conf.set("sedona.join.gridtype", grille)
            partitionnee = JOINTURE.format(indice="")
            duree, lignes = chrono(sedona, partitionnee)
            resultats.append(Strategie(grille, duree, sum(l.nb_detections for l in lignes),
                                       operateur_jointure(sedona, partitionnee)))
    finally:
        for seuil in SEUILS_DIFFUSION:
            sedona.conf.unset(seuil)
    return resultats


# --- T4.6 : reprojection et récurrence par cellule de 1 km sur la zone d'étude

def point_test(sedona, lon: float = -6.15, lat: float = 35.19) -> str:
    """Même point reprojeté par Sedona et par PostGIS : les coordonnées doivent coïncider."""
    return sedona.sql(f"SELECT ST_AsText(ST_Transform(ST_Point({lon}, {lat}), 'EPSG:4326', 'EPSG:32629')) AS p") \
                 .first().p


def lire_zone(sedona) -> DataFrame:
    """Zone d'étude lue dans PostGIS et remise en degrés : même filtre qu'à l'import des feux (It1)."""
    zone = (lire_postgis(sedona, "SELECT ST_AsText(ST_Transform(geom, 4326)) AS wkt FROM feuxsig.zone_etude")
            .selectExpr("ST_GeomFromWKT(wkt) AS geom"))
    zone.createOrReplaceTempView("zone")
    return zone


def recurrence(sedona, satellite: str = "N") -> DataFrame:
    """Années avec feu et détections par cellule de 1 km (32629), mêmes règles que analyses.calculer_recurrence."""
    return sedona.sql(f"""
        SELECT CAST(floor(ST_X(g) / 1000) AS INT) AS i, CAST(floor(ST_Y(g) / 1000) AS INT) AS j,
               CAST(count(DISTINCT annee) AS INT) AS nb_annees, CAST(count(*) AS INT) AS nb_detections
        FROM (SELECT f.annee, ST_Transform(f.geom, 'EPSG:4326', 'EPSG:32629') AS g
              FROM feux f JOIN zone z ON ST_Intersects(z.geom, f.geom)
              WHERE f.satellite = '{satellite}')
        GROUP BY 1, 2""")
