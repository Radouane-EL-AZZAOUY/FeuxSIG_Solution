# FeuxSIG

Système d'information géographique sur les feux de forêt d'une province du nord du Maroc (Larache ou Chefchaouen) : historique des feux, douars exposés, carte de risque, traitement Big Data avec Sedona, alertes en temps réel avec Kafka et carte web en tuiles vectorielles.

Le projet est réalisé en 7 itérations (It0 à It6) ; chacune est une branche `it<n>` fusionnée dans `main` et marquée d'un tag `it<n>` une fois ses critères d'acceptation atteints.

## Démarrage rapide

Prérequis : Docker Desktop (6 à 8 Go de mémoire quand Sedona tourne), Git, QGIS. Les scripts sont en Bash (Git Bash sous Windows). Aucun client PostgreSQL ni GDAL n'est requis sur le poste : `psql`, `raster2pgsql` et GDAL tournent dans des conteneurs, à la même version sur les deux postes.

```bash
cp .env.example .env              # puis adapter : mot de passe, port, province, machine
docker compose up -d              # base PostGIS
scripts/construire_base.sh        # rejoue toutes les étapes depuis les scripts du dépôt
scripts/verifier.sh               # critères d'acceptation de toutes les itérations
```

Si un PostgreSQL local occupe déjà le port 5432, mettre `POSTGRES_PORT=5434` (ou un autre port libre) dans `.env`.

## Architecture

Le dépôt applique les principes d'architecture propre (dépendances dirigées vers le cœur, détails techniques en périphérie), SOLID et DRY à ce qu'il contient : des données, du SQL, des scripts et, à partir de It4, du Python.

| Principe | Application dans FeuxSIG |
| --- | --- |
| Couches et règle de dépendance | Trois schémas : `brut` (imports tels quels) → `feuxsig` (modèle GeoUML, 32629) → `analyses` (résultats recalculables). Une couche ne lit que la précédente ; seul `sql/02_transformer.sql` passe de `brut` à `feuxsig`. |
| Configuration unique | `.env` est la seule source des réglages (base, port, province, topic Kafka) ; Docker Compose, les scripts Bash et le code Python le lisent. |
| Responsabilité unique (S) | Un script = une étape numérotée et rejouable : extensions, schéma, import, transformation, qualité, chaque analyse. |
| Ouvert / fermé (O) | `scripts/construire_base.sh` exécute les fonctions `etapes_itN` ; `scripts/verifier.sh` charge `scripts/controles/itN.sh`. Une nouvelle itération ajoute ses étapes et ses contrôles sans modifier le moteur. |
| Inversion de dépendance (D) | Les scripts appellent des abstractions (`requete`, `executer_sql`, `gdal`) définies une seule fois dans `scripts/lib/commun.sh`, jamais `docker` ou `psql` directement. |
| DRY | Bibliothèque Bash commune, connexion libpq déclarée une fois dans `docker-compose.yml`, fonctions SQL utilitaires partagées par les itérations. |

## Services

| Service | Image | Rôle | Démarrage |
| --- | --- | --- | --- |
| `db` | `postgis/postgis:17-3.5` | PostgreSQL 17, PostGIS 3.5, raster | `docker compose up -d` |
| `gdal` | `ghcr.io/osgeo/gdal:ubuntu-small-3.10.3` | ogr2ogr, gdalwarp (imports) | à la demande, par les scripts |
| `kafka`, `kafka-init` | `apache/kafka:3.9.0` | flux temps réel, création du topic | `docker compose --profile temps-reel up -d` |
| `sedona` | `apache/sedona:1.9.1` | Spark, Sedona, JupyterLab (http://localhost:8888) | `docker compose --profile bigdata up -d` |

## Itérations

### It0 · Socle technique

```bash
docker compose up -d
docker compose --profile temps-reel --profile bigdata up -d   # Kafka (topic créé automatiquement) et Sedona
scripts/construire_base.sh it0                                # extensions et schémas
scripts/verifier.sh it0                                       # contrôles 1 à 6
```

Le contrôle 6 (Sedona) exécute `sedona/test_sedona.py` dans le conteneur ; le notebook `sedona/00_test_sedona.ipynb` lance le même test depuis JupyterLab. `raster2pgsql` n'existe pas dans l'image `postgis/postgis` : le contrôle 5 vérifie celui du poste (binaires PostGIS des labs).

Connexion QGIS (T0.8) : `scripts/configurer_service_pg.sh` déclare le service PostgreSQL `feuxsig` sur le poste ; dans QGIS, nouvelle connexion PostGIS avec « Service : feuxsig ». Aucun mot de passe n'entre dans un projet QGIS ni dans Git.

Outils au quotidien : `scripts/executer_sql.sh <fichier>` exécute un script de `sql/` dans la base, en une transaction.

## Arborescence

```
├─ docker-compose.yml       services et profils
├─ .env.example             modèle de configuration (copier en .env)
├─ donnees/                 téléchargements, non versionnés ; SOURCES.md les trace
├─ sql/                     scripts numérotés, rejouables
├─ scripts/
│  ├─ lib/                  commun.sh (config, base, outils), controles.sh (vocabulaire des contrôles)
│  ├─ controles/            critères d'acceptation, un fichier par itération
│  ├─ construire_base.sh    reconstruction depuis les scripts
│  └─ verifier.sh           exécution des contrôles
├─ sedona/                  notebooks et scripts Spark
└─ docs/                    mesures, qualité, validation, rapport
```

## Règles de travail

- `main` ne reçoit que des fusions d'itération terminée ; messages de commit en français, préfixés par l'itération (`it2: index GiST et mesures R1-R3`).
- Aucun fichier de données, secret ou dump dans Git ; chaque téléchargement est tracé dans `donnees/SOURCES.md`.
- Toute géométrie de `feuxsig` et `analyses` est en EPSG:32629, avec un type précis (`GEOMETRY(Point, 32629)`…).
- Le schéma des résultats s'appelle `analyses` et non `analyse` comme dans le plan : `ANALYSE` est un mot réservé de PostgreSQL (synonyme d'`ANALYZE`), qui obligerait à écrire `"analyse".table` partout.
- En-tête de chaque fichier SQL : exigence, itération, auteur (`-- F5 · Douars exposés · It2 · A`).
