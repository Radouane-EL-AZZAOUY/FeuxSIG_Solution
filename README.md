# FeuxSIG

Système d'information géographique sur les feux de forêt d'une province du nord du Maroc (Larache ou Chefchaouen) : historique des feux, douars exposés, carte de risque, traitement Big Data avec Sedona, alertes en temps réel avec Kafka et carte web en tuiles vectorielles.

Le projet est réalisé en 7 itérations (It0 à It6) ; chacune est une branche `it<n>` fusionnée dans `main` et marquée d'un tag `it<n>` une fois ses critères d'acceptation atteints.

![Vue d'ensemble de FeuxSIG](docs/images/vue_ensemble.png)

## Documentation

| Document | Contenu |
| --- | --- |
| [Guide d'installation et d'exécution](docs/guide.md) | prérequis, trois parcours (jeu d'essai, données réelles, sauvegarde finale), démo, dépannage |
| [Architecture technique](docs/architecture.md) | services, couches de données, chaîne de chaque itération, vérification : 22 diagrammes |
| [Modèle GeoUML](docs/modele.md) | schéma `feuxsig` et son diagramme de classes |
| [Rapport](docs/rapport/rapport.md) | résultats sur la province de Larache |
| [Mesures](docs/mesures.md), [qualité](docs/qualite.md), [validation](docs/validation.md) | tableaux régénérés depuis la base par `scripts/rapporter.sh` |
| [Démonstration](docs/demo.md) | scénario de 10 minutes et répétition technique |

Les diagrammes sont écrits en Mermaid dans les documents (GitHub les affiche) et exportés en PNG dans `docs/images/` par `scripts/exporter_diagrammes.sh`, pour le rapport et le diaporama.

## Démarrage rapide

Prérequis : Docker Desktop (6 à 8 Go de mémoire quand Sedona tourne), Git, QGIS. Les scripts sont en Bash (Git Bash sous Windows). Aucun client PostgreSQL ni GDAL n'est requis sur le poste : `psql`, `raster2pgsql` et GDAL tournent dans des conteneurs, à la même version sur les deux postes.

```bash
cp .env.example .env              # puis adapter : mot de passe, port, province, machine
docker compose up -d              # base PostGIS
scripts/construire_base.sh        # rejoue toutes les étapes depuis les scripts du dépôt
scripts/verifier.sh               # critères d'acceptation de toutes les itérations
```

Pas à pas, avec les durées mesurées, la restauration de la base finale et le dépannage : [docs/guide.md](docs/guide.md).

Si un PostgreSQL local occupe déjà le port 5432, mettre `POSTGRES_PORT=5434` (ou un autre port libre) dans `.env`. PostgreSQL ne lit `POSTGRES_PASSWORD` qu'à la création du volume : pour changer le mot de passe ensuite, modifier `.env` puis lancer `scripts/changer_mot_de_passe.sh` (il recrée aussi les conteneurs qui le portent).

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
| `tuiles` | `pramsey/pg_tileserv:20240614` | tuiles vectorielles MVT (http://localhost:7800) | `docker compose --profile web up -d` |

## Itérations

### It0 · Socle technique

```bash
docker compose up -d
docker compose --profile temps-reel --profile bigdata up -d   # Kafka (topic créé automatiquement) et Sedona
scripts/construire_base.sh it0                                # extensions et schémas
scripts/verifier.sh it0                                       # contrôles 1 à 7
```

Le contrôle 6 (Sedona) exécute `sedona/test_sedona.py` dans le conteneur ; le notebook `sedona/00_test_sedona.ipynb` lance le même test depuis JupyterLab. `raster2pgsql` n'existe pas dans l'image `postgis/postgis` : le contrôle 5 vérifie celui du poste (binaires PostGIS des labs).

Connexion QGIS (T0.8) : `scripts/configurer_service_pg.sh` déclare le service PostgreSQL `feuxsig` sur le poste ; dans QGIS, nouvelle connexion PostGIS avec « Service : feuxsig ». Aucun mot de passe n'entre dans un projet QGIS ni dans Git.

Outils au quotidien : `scripts/executer_sql.sh <fichier>` exécute un script de `sql/` dans la base, en une transaction.

### It1 · Données réelles et modèle

```bash
scripts/telecharger_donnees.sh osm firms   # Geofabrik Maroc (≈ 740 Mo) et CSV FIRMS 2012-2025, tracés dans donnees/SOURCES.md
scripts/construire_base.sh it1             # schéma, imports dans brut, transformation vers feuxsig, rapport qualité
scripts/verifier.sh it1                    # province, qualité, feux par année, partitions, doublons, rattachement, casernes
scripts/rapporter.sh qualite               # chiffres de docs/qualite.md
scripts/tester_sauvegarde.sh it1           # dump sauvegardes/it1.dump, restauration, mêmes chiffres
```

La chaîne d'import passe par trois couches : les fichiers vont tels quels dans `brut` (ogr2ogr lit les shapefiles directement dans le zip ; les CSV sont chargés d'après leur en-tête), puis `sql/02_transformer.sql`, seul passage vers `feuxsig`, reprojette en 32629, répare les géométries, filtre la zone (province + 10 km) et rattache les douars aux communes. Les conversions (`en_surface`, `point_lonlat`, `heure_firms`…) sont des fonctions SQL de `01_schema.sql`, réutilisées en It5. Le modèle est décrit dans [docs/modele.md](docs/modele.md).

Les casernes absentes d'OSM s'ajoutent dans `donnees/casernes_complement.csv` (nom, latitude, longitude, source).

#### Jeu d'essai

Toute la chaîne se teste sans téléchargement sur un jeu synthétique déterministe (`tests/jeu_essai/`) : mêmes tables brutes que les imports réels, autour d'une province de la forme de Larache, avec des pièges volontaires (nom de province en arabe, polygone invalide, doublons, feux hors zone).

```bash
JEU=essai BASE=feuxsig_essai scripts/construire_base.sh --neuve   # base séparée, créée au besoin
BASE=feuxsig_essai scripts/verifier.sh
```

L'étape `donnees` de `construire_base.sh` choisit la provenance (`JEU=reel` par défaut, ou `essai`) : le reste de la chaîne ne change pas.

### It2 · Analyses vectorielles et index

```bash
scripts/construire_base.sh it2                          # index GiST, historique (F3), douars exposés v1 (F5)
scripts/executer_sql.sh analyses/mesures_index.sql      # R1 à R4 sans puis avec index (2 exécutions, la seconde retenue)
scripts/verifier.sh it2
scripts/rapporter.sh mesures                            # tableau de docs/mesures.md
```

Une seule mécanique de mesure sert tout le projet : `analyses.mesurer(code, état, requête)` exécute deux fois `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)`, garde la seconde et enregistre dans `analyses.mesure` les temps d'exécution et de planification, les blocs lus, les nœuds du plan, les index et les tables lus, le volume et la machine. Les requêtes repères R1 à R4 sont écrites une fois dans `analyses.requete_repere` et remesurées en It6 après `CLUSTER` ; R4 reprend la recherche KNN de R3 sur une table assez grande (douars) pour que l'index serve.

Résultats : vues `analyses.feux_par_foret`, `analyses.part_hors_foret`, `analyses.routes_coupees` (matrice DE-9IM), `analyses.routes_dans_zones` (longueur de routes dans les zones, `ST_Length` de `ST_Intersection`), tables `analyses.zones_detectees` et `analyses.douar_exposition`, vue cartographique `analyses.douars_carte` (QGIS, T2.8).

### It3 · Raster et carte de risque

```bash
scripts/telecharger_donnees.sh raster     # tuiles Copernicus DEM et WorldCover 2021 couvrant la zone, WorldPop (≈ 270 Mo)
scripts/construire_base.sh it3            # grille commune, pente, végétation, historique, risque, douars, validation 2022
scripts/verifier.sh it3
scripts/rapporter.sh validation           # docs/validation.md
scripts/executer_sql.sh raster/forets_worldcover.sql   # option T3.10 : forêts OSM contre WorldCover
```

`scripts/preparer_raster.sh` passe les trois sources par la même commande `gdalwarp` (32629, 100 m, `-tap`, découpe à la zone) : c'est ce qui garantit que P, V et H sont alignés pour `ST_MapAlgebra`, et `analyses.calculer_risque()` refuse de calculer sinon. Le rééchantillonnage suit la nature de la couche : bilinéaire pour le relief, classe majoritaire pour l'occupation du sol, somme pour la population. `raster2pgsql` vient des binaires PostGIS du poste.

Chaque étape est une fonction SQL réutilisée : `calculer_recurrence(année exclue)`, `construire_historique(source)`, `calculer_risque()`, `classer_douars()`. La validation enchaîne la carte sans 2022, la mesure, puis la carte finale ; It4 reconstruit H depuis la récurrence calculée par Sedona avec les mêmes fonctions. Résultats : rasters `analyses.pente_cl`, `vegetation_cl`, `historique`, `risque`, colonnes `classe_risque` et `population_500m` de `douar_exposition`, vue `analyses.douars_prioritaires`.

### It4 · Big Data avec Sedona

```bash
scripts/telecharger_donnees.sh firms_med ne   # VIIRS S-NPP 2012-2025 et NOAA-20 2018-2025 des 22 pays du bassin, Natural Earth
docker compose --profile bigdata up -d        # Spark, Sedona, JupyterLab (http://localhost:8888), interface Spark :4040
scripts/construire_base.sh it4                # régions en WKT, Sedona, cohérence avec It3, même jointure dans PostGIS
scripts/verifier.sh it4
scripts/rapporter.sh sedona mesures           # docs/mesures.md
```

Les fichiers annuels par pays remplacent la demande d'archive FIRMS (la parade prévue par le plan) : ils se téléchargent directement. Le code Spark est dans `sedona/feuxsig_sedona.py`, une fonction par étape ; `sedona/01_recurrence.py` les enchaîne sans JupyterLab et le notebook `sedona/01_recurrence.ipynb` les déroule pas à pas. Sedona lit la zone d'étude et écrit ses résultats dans PostGIS par JDBC (pilote téléchargé une fois, gardé dans le volume `sedona-ivy`).

La cohérence se vérifie dans PostGIS (`sql/bigdata/coherence.sql`) : même récurrence cellule par cellule, même couche H reconstruite depuis la table Sedona, même point de test reprojeté. Jeu d'essai : `JEU=essai` génère une archive synthétique d'un million de détections (`scripts/generer_essai_med.sh`), sans toucher à la zone d'étude.

### It5 · Temps réel avec Kafka

```bash
python -m venv .venv                                  # Windows : py -3 -m venv .venv
.venv/Scripts/pip install -r kafka/requirements.txt   # ailleurs : .venv/bin/pip
docker compose --profile temps-reel up -d             # Kafka et création du topic detections_feux
scripts/construire_base.sh it5                        # fonction d'enregistrement, vues des alertes et de la latence
scripts/tester_flux.sh                                # rejeu de juillet 2022 sans puis avec arrêt brutal du consommateur
scripts/verifier.sh it5
scripts/rapporter.sh latence                          # docs/mesures.md
```

En service : `.venv/Scripts/python kafka/consommateur.py` dans un terminal, `.venv/Scripts/python kafka/producteur.py api` dans un autre (API FIRMS toutes les 15 minutes, `FIRMS_MAP_KEY` dans `.env`), ou `producteur.py rejeu <fichier>` pour rejouer une période exportée par `scripts/exporter_rejeu.sh`.

Le code Python suit une architecture propre (ports et adaptateurs) :

| Couche | Contenu | Dépend de |
| --- | --- | --- |
| `kafka/flux/domaine` | `Detection`, `MessageDetection`, erreurs, ports (`SourceDetections`, `Publicateur`, `Abonnement`, `DepotDetections`, `Horloge`) | rien |
| `kafka/flux/application` | cas d'utilisation : publier les nouvelles détections, rejouer une période, consommer | domaine |
| `kafka/flux/infrastructure` | adaptateurs : API FIRMS et CSV, Kafka (confluent-kafka), PostGIS (psycopg), JSON, configuration `.env`, horloge | domaine |
| `kafka/producteur.py`, `kafka/consommateur.py` | points d'entrée : assemblent les adaptateurs et les cas d'utilisation | tout |

Les cas d'utilisation se testent avec des doublures en mémoire, sans Kafka ni base : `cd kafka && ../.venv/Scripts/python -m pytest`. Livraison « au moins une fois » et dépôt idempotent : l'offset n'est validé qu'après la transaction (feu + alertes, fonction SQL `feuxsig.enregistrer_detection`), une détection déjà connue ne crée rien, une donnée illisible est écartée sans bloquer le topic, une panne de la base remonte sans valider l'offset.

### It6 · Optimisation, diffusion et rendu

```bash
scripts/construire_base.sh it6                   # structure, carte vectorisée, fonctions MVT, élagage (P1), CLUSTER
docker compose --profile web up -d               # pg_tileserv : http://localhost:7800
.venv/Scripts/python web/serveur.py              # carte : http://localhost:8081 (paramètres ?tuiles=…&centre=lon,lat)
scripts/configurer_service_pg.sh                 # service PostgreSQL « feuxsig » du poste
scripts/generer_qgis.sh                          # qgis/feuxsig.qgz, styles .qml et cartes du rapport, avec PyQGIS
scripts/tester_projet_qgis.sh                    # comme sur l'autre poste : sauvegarde restaurée, projet ouvert, couches vérifiées
scripts/repeter_demo.sh                          # répétition technique de la démo, chronométrée (docs/demo.md)
scripts/verifier.sh it6
scripts/rapporter.sh mesures sedona latence validation qualite
scripts/tester_sauvegarde.sh feuxsig_final       # sauvegarde finale, restauration, mêmes chiffres
```

Les trois couches web (`analyses.tuile_risque`, `tuile_douars`, `tuile_alertes`) sont des fonctions `(z, x, y) → bytea` publiées par pg_tileserv ; deux fonctions utilitaires portent une seule fois l'emprise et la géométrie des tuiles. La page MapLibre déclare chaque couche une fois (source et style) et rafraîchit les alertes toutes les 30 secondes. `web/serveur.py` sert la page et relaie `/tuiles/` vers pg_tileserv sur la même adresse : la carte se partage par un tunnel (VS Code) en ne transférant qu'un port ([guide](docs/guide.md#partager-la-carte-par-un-tunnel-vs-code)). Le projet QGIS ne contient que le nom du service PostgreSQL : il s'ouvre sur tout poste où `configurer_service_pg.sh` a tourné, sans mot de passe dans le fichier.

La page est contrôlée dans un vrai navigateur par `web/capturer.mjs` (Node 22 et Chrome ou Edge, sans fenêtre) : couches dessinées, aucune erreur de console (contrôle It6 n° 6). Le même outil produit les captures du rapport et de secours pour la démo :

```bash
node web/capturer.mjs web/index.html docs/rapport/images/carte_web.png --requete "centre=-5.95,35.15&zoom=9" --carte
scripts/exporter_diagrammes.sh   # diagrammes Mermaid de docs/ en PNG (modèle GeoUML, architecture, guide)
```

Le scénario de démonstration est dans [docs/demo.md](docs/demo.md) et le rapport dans [docs/rapport/rapport.md](docs/rapport/rapport.md), avec ses cartes dans `docs/rapport/images/`.

## Reconstruire et vérifier tout le projet

```bash
docker compose --profile temps-reel --profile bigdata --profile web up -d
scripts/construire_base.sh --neuve                    # It0 à It6, depuis une base vide
scripts/executer_sql.sh analyses/mesures_index.sql    # mesures sans / avec index
scripts/tester_flux.sh                                # flux temps réel
scripts/verifier.sh                                   # tous les critères d'acceptation
```

Sur les données réelles, une seule contrainte d'ordre : les tuiles raster se choisissent d'après la zone d'étude, qui n'existe qu'une fois It1 construite (`telecharger_donnees.sh` reporte `raster` sinon, sans bloquer les autres jeux).

```bash
scripts/telecharger_donnees.sh osm firms firms_med ne   # firms_med est long : il peut tourner pendant la suite
scripts/construire_base.sh it0 it1 it2                  # la zone d'étude existe à partir d'ici
scripts/telecharger_donnees.sh raster
scripts/construire_base.sh it3 it4 it5 it6
```

Sur le jeu d'essai, préfixer les commandes par `JEU=essai BASE=feuxsig_essai` (et démarrer pg_tileserv avec `TUILES_BASE=feuxsig_essai`). Restent manuels, comme le prévoit le plan : la validation de la province par l'encadrant, la clé FIRMS et une heure en mode API, le contrôle visuel dans QGIS, la restauration sur l'autre poste, la démonstration chronométrée.

## Arborescence

```
├─ docker-compose.yml       services et profils
├─ .env.example             modèle de configuration (copier en .env)
├─ donnees/                 téléchargements, non versionnés ; SOURCES.md les trace
├─ sql/                     scripts numérotés, rejouables (brut/ : tables d'accueil des CSV)
├─ scripts/
│  ├─ lib/                  commun.sh (config, base, CSV, documents, outils), controles.sh (vocabulaire des contrôles)
│  ├─ controles/            critères d'acceptation, un fichier par itération
│  ├─ construire_base.sh    reconstruction depuis les scripts
│  ├─ verifier.sh           exécution des contrôles
│  ├─ telecharger_*, importer_*, rapporter.sh, sauvegarder.sh, restaurer.sh, tester_sauvegarde.sh
├─ tests/jeu_essai/         données synthétiques pour tester la chaîne sans téléchargement
├─ sedona/                  module Spark, script et notebooks (It4)
├─ kafka/                   flux temps réel en ports et adaptateurs, producteur, consommateur, tests (It5)
├─ web/                     carte MapLibre en tuiles vectorielles, capturer.mjs (contrôle et captures) (It6)
├─ qgis/                    projet feuxsig.qgz, styles .qml, générateur et cartes PyQGIS (It6)
└─ docs/                    guide, architecture, modèle, mesures, qualité, validation, démo, rapport ; images/ : diagrammes en PNG
```

## Règles de travail

- `main` ne reçoit que des fusions d'itération terminée ; messages de commit en français, préfixés par l'itération (`it2: index GiST et mesures R1-R3`).
- Aucun fichier de données, secret ou dump dans Git ; chaque téléchargement est tracé dans `donnees/SOURCES.md`.
- Toute géométrie de `feuxsig` et `analyses` est en EPSG:32629, avec un type précis (`GEOMETRY(Point, 32629)`…).
- Le schéma des résultats s'appelle `analyses` et non `analyse` comme dans le plan : `ANALYSE` est un mot réservé de PostgreSQL (synonyme d'`ANALYZE`), qui obligerait à écrire `"analyse".table` partout.
- En-tête de chaque fichier SQL : exigence, itération, auteur (`-- F5 · Douars exposés · It2 · A`).
