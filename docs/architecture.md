# Architecture technique de FeuxSIG

Ce document explique **comment FeuxSIG est construit** : les services, les données, les traitements de chaque itération et la façon dont tout se vérifie. Chaque partie commence par l'essentiel en deux lignes, puis un diagramme, puis les détails et les fichiers concernés. Pour installer et lancer le projet, voir le [guide d'installation et d'exécution](guide.md).

Les diagrammes sont écrits en Mermaid dans ce fichier (source dépliable sous chaque image ; GitHub l'affiche aussi directement) et exportés en PNG dans [`images/`](images/) par `scripts/exporter_diagrammes.sh`, pour le rapport et le diaporama.

**Code couleur des diagrammes**

| Couleur | Signification |
| --- | --- |
| 🟨 jaune | schéma `brut` : données importées telles quelles |
| 🟩 vert | schéma `feuxsig` : modèle GeoUML propre, en EPSG:32629 |
| 🟦 bleu | schéma `analyses` : résultats recalculables |
| 🟪 violet | diffusion : tuiles, carte web, QGIS |
| ⬜ gris | sources, outils, scripts |
| 🟥 rouge | erreur, panne, cas refusé |

## Sommaire

1. [Vue d'ensemble](#1-vue-densemble)
2. [Infrastructure : services Docker](#2-infrastructure--services-docker)
3. [Données : trois couches](#3-données--trois-couches)
4. [Construction et principes du code](#4-construction-et-principes-du-code)
5. [It1 · Import des données réelles](#5-it1--import-des-données-réelles)
6. [It2 · Analyses vectorielles et mesures](#6-it2--analyses-vectorielles-et-mesures)
7. [It3 · Carte de risque raster](#7-it3--carte-de-risque-raster)
8. [It4 · Big Data avec Sedona](#8-it4--big-data-avec-sedona)
9. [It5 · Temps réel avec Kafka](#9-it5--temps-réel-avec-kafka)
10. [It6 · Optimisation et diffusion](#10-it6--optimisation-et-diffusion)
11. [Vérification et qualité](#11-vérification-et-qualité)
12. [Organisation Git](#12-organisation-git)
13. [Index des images](#13-index-des-images)

## 1. Vue d'ensemble

> **En bref.** Des sources ouvertes entrent dans PostgreSQL/PostGIS, traversent trois schémas (`brut` → `feuxsig` → `analyses`) et ressortent en carte web, en projet QGIS et en alertes. Spark/Sedona traite l'archive trop grosse pour la province seule ; Kafka apporte les détections en temps quasi réel.

![Vue d'ensemble de FeuxSIG](images/vue_ensemble.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/vue_ensemble.png -->
```mermaid
flowchart LR
  subgraph S["Sources ouvertes"]
    direction TB
    OSM["OpenStreetMap<br/>Geofabrik Maroc"]
    FIRMS["NASA FIRMS<br/>VIIRS 375 m, 2012-2025"]
    RAS["Copernicus DEM, ESA WorldCover,<br/>WorldPop"]
    MED["Archive FIRMS du bassin<br/>méditerranéen, 6,9 M points"]
    API["API FIRMS<br/>temps quasi réel"]
  end
  subgraph I["Ingestion · It1, It3"]
    direction TB
    OGR["ogr2ogr<br/>shapefiles lus dans le zip"]
    COPY["copie CSV par psql<br/>colonnes d'après l'en-tête"]
    WARP["gdalwarp puis raster2pgsql<br/>grille commune de 100 m"]
  end
  subgraph DB["PostgreSQL 17 + PostGIS 3.5"]
    direction LR
    BRUT[("brut<br/>imports tels quels")]
    FX[("feuxsig<br/>modèle GeoUML, EPSG:32629")]
    AN[("analyses<br/>résultats recalculables")]
    BRUT -->|"02_transformer.sql"| FX
    FX -->|"SQL, ST_MapAlgebra"| AN
  end
  subgraph T["Traitements spécialisés"]
    direction TB
    SED["Spark + Sedona · It4<br/>jointures sur 6,9 M points"]
    KAF["Kafka · It5<br/>producteur → topic → consommateur"]
  end
  subgraph D["Diffusion · It6"]
    direction TB
    TS["pg_tileserv<br/>tuiles vectorielles MVT"]
    WEB["Carte web MapLibre"]
    QG["QGIS<br/>projet et cartes du rapport"]
  end
  OSM --> OGR --> BRUT
  FIRMS --> COPY --> BRUT
  RAS --> WARP --> AN
  MED --> SED
  SED -->|"JDBC"| AN
  API --> KAF
  KAF -->|"enregistrer_detection()"| FX
  AN --> TS --> WEB
  FX --> QG
  AN --> QG
  classDef src fill:#eef2f7,stroke:#64748b,color:#1e293b
  classDef brut fill:#fef3c7,stroke:#b45309,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef diffusion fill:#ede9fe,stroke:#6d28d9,color:#1e293b
  class OSM,FIRMS,RAS,MED,API,OGR,COPY,WARP,SED,KAF src
  class BRUT brut
  class FX modele
  class AN analyses
  class TS,WEB,QG diffusion
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  class S,I,DB,T,D cadre
```

</details>

**Où chaque exigence est réalisée**

| Exigence | Itération | Réalisation | Résultat principal |
| --- | --- | --- | --- |
| F1 · Modèle et données | It1 | [`01_schema.sql`](../sql/01_schema.sql), imports, [`02_transformer.sql`](../sql/02_transformer.sql) | 9 tables en 32629 ([modèle](modele.md)) |
| F2 · Qualité | It1 | [`03_qualite.sql`](../sql/03_qualite.sql) | 0 géométrie invalide ou vide ([qualite.md](qualite.md)) |
| F3 · Historique des feux | It2 | [`analyses/f3_historique.sql`](../sql/analyses/f3_historique.sql) | feux par forêt, zones détectées, routes coupées |
| F4 · Carte de risque | It3 | [`sql/raster/`](../sql/raster/) | raster 100 m, classes 1 à 4, gain de 3,2 en validation |
| F5 · Douars exposés | It2, It3 | [`f5_douars_v1.sql`](../sql/analyses/f5_douars_v1.sql), [`raster/douars.sql`](../sql/raster/douars.sql) | 1 075 douars classés par priorité |
| Big Data | It4 | [`sedona/`](../sedona/) | jointure de 6,9 M points, trois stratégies comparées |
| F7 · Temps réel | It5 | [`kafka/`](../kafka/), [`temps_reel.sql`](../sql/temps_reel.sql) | alertes en moins de 1,4 s (95e centile) |
| F6 · Diffusion | It6 | [`tuiles.sql`](../sql/optimisation/tuiles.sql), [`web/`](../web/), [`qgis/`](../qgis/) | carte web et projet QGIS |

## 2. Infrastructure : services Docker

> **En bref.** Tout ce qui est serveur tourne dans Docker Compose ; chaque service a son profil et ne démarre que si on en a besoin. Le poste n'a besoin que de Docker, Git Bash et, selon les itérations, Python, QGIS et Node. `.env` est la seule source des réglages.

![Services Docker, profils et connexions](images/infrastructure.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/infrastructure.png -->
```mermaid
flowchart TB
  subgraph POSTE["Poste de travail"]
    SH["scripts/*.sh<br/>Bash"]
    R2P["raster2pgsql<br/>binaires PostGIS"]
    PY[".venv Python<br/>producteur, consommateur"]
    QGIS["QGIS 3.40<br/>service feuxsig"]
    NAV["Navigateur<br/>carte web, JupyterLab"]
  end
  subgraph DC["Docker Compose"]
    subgraph P1["profil outils"]
      GDAL["gdal<br/>ogr2ogr, gdalwarp"]
    end
    subgraph P2["profil temps-reel"]
      KINIT["kafka-init<br/>crée le topic"] --> KAFKA["kafka<br/>Kafka 3.9, KRaft"]
    end
    subgraph P3["profil bigdata"]
      SEDONA["sedona<br/>Spark 4.0, Sedona 1.9.1"]
    end
    subgraph P4["profil web"]
      TILES["tuiles<br/>pg_tileserv"]
    end
    subgraph P0["profil par défaut"]
      DB[("db<br/>PostgreSQL 17, PostGIS 3.5")]
      VOL[("volume pgdata")]
    end
  end
  SH -->|"docker compose run"| GDAL
  SH -->|"docker compose exec psql"| DB
  R2P -->|"tube SQL"| DB
  PY -->|":9092"| KAFKA
  PY -->|"port du .env"| DB
  QGIS -->|"port du .env"| DB
  NAV -->|":8888"| SEDONA
  NAV -->|":7800"| TILES
  GDAL -->|"réseau interne"| DB
  SEDONA -->|"JDBC"| DB
  TILES -->|"SQL"| DB
  DB --- VOL
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef diffusion fill:#ede9fe,stroke:#6d28d9,color:#1e293b
  class POSTE,DC,P0,P1,P2,P3,P4 cadre
  class SH,R2P,PY,GDAL,KINIT,KAFKA,SEDONA outil
  class DB,VOL modele
  class QGIS,NAV,TILES diffusion
```

</details>

| Service | Image | Profil | Port du poste | Rôle |
| --- | --- | --- | --- | --- |
| `db` | `postgis/postgis:17-3.5` (887 Mo) | par défaut | `POSTGRES_PORT` (5432 par défaut) | base unique : vecteur, raster, résultats |
| `gdal` | `ghcr.io/osgeo/gdal:ubuntu-small-3.10.3` (555 Mo) | `outils` | — | `ogr2ogr`, `gdalwarp`, lancé à la demande par les scripts |
| `kafka`, `kafka-init` | `apache/kafka:3.9.0` (627 Mo) | `temps-reel` | 9092 | courtier sans ZooKeeper (KRaft) ; topic `detections_feux`, 3 partitions, 7 jours |
| `sedona` | `apache/sedona:1.9.1` (11,4 Go) | `bigdata` | 8888 (JupyterLab), 4040 (Spark) | Spark et Sedona, notebooks de `sedona/` |
| `tuiles` | `pramsey/pg_tileserv:20240614` (64 Mo) | `web` | 7800 | publie les fonctions MVT de la base |

Points clés :

- **Mêmes outils sur tous les postes.** `psql` et GDAL tournent dans les conteneurs : aucune différence de version entre les deux postes du binôme. Seul `raster2pgsql` vient du poste (il est absent de l'image `postgis/postgis`) ; il écrit du SQL que `psql` exécute dans le conteneur.
- **Connexion déclarée une fois.** Les variables de connexion du conteneur `gdal` sont une ancre YAML (`x-connexion-pg`) de [`docker-compose.yml`](../docker-compose.yml) ; les scripts Bash, Python et Compose lisent tous [`.env`](../.env.example).
- **Mot de passe.** PostgreSQL ne lit `POSTGRES_PASSWORD` qu'à la création du volume `pgdata` ; `scripts/changer_mot_de_passe.sh` l'applique ensuite. QGIS passe par le service PostgreSQL `feuxsig` : aucun mot de passe dans le projet ni dans Git.

## 3. Données : trois couches

> **En bref.** Les fichiers téléchargés vont tels quels dans `brut` ; un seul script, `02_transformer.sql`, les nettoie vers le modèle `feuxsig` ; tout ce qui se calcule va dans `analyses` et peut être supprimé puis recalculé. Une couche ne lit que la précédente.

![Les trois couches de données](images/couches_donnees.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/couches_donnees.png -->
```mermaid
flowchart TB
  subgraph B["brut · EPSG:4326"]
    B1["osm_limites, osm_places, osm_landuse,<br/>osm_roads, osm_water, osm_pois"]
    B2["firms<br/>CSV FIRMS du Maroc"]
    B3["casernes_complement<br/>saisie sourcée"]
    B4["firms_med, regions_med<br/>comparaison de It4"]
  end
  T["02_transformer.sql<br/>une transaction, rejouable"]
  subgraph F["feuxsig · EPSG:32629"]
    direction TB
    F1["province<br/>zone_etude"]
    F2["commune<br/>douar"]
    F3["foret, route,<br/>plan_eau, caserne"]
    F4["feu<br/>partitionné par année"]
    F5["alerte<br/>écrite par le flux Kafka"]
  end
  subgraph A["analyses · recalculable"]
    direction TB
    A1["vecteur<br/>feux_par_foret, zones_detectees,<br/>routes_coupees, routes_dans_zones,<br/>douar_exposition"]
    A2["raster<br/>mnt, pente_cl, vegetation_cl,<br/>historique, risque"]
    A3["Big Data<br/>recurrence_1km_sedona,<br/>sedona_strategies"]
    A4["diffusion<br/>risque_polygones,<br/>fonctions tuile_*"]
    A5["mesures<br/>mesure, requete_repere"]
  end
  B1 & B2 & B3 --> T --> F
  F --> A
  classDef cbrut fill:#fffbeb,stroke:#b45309,color:#1e293b
  classDef cmodele fill:#f0fdf4,stroke:#15803d,color:#1e293b
  classDef canalyses fill:#eff6ff,stroke:#1d4ed8,color:#1e293b
  classDef brut fill:#fef3c7,stroke:#b45309,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  class B cbrut
  class F cmodele
  class A canalyses
  class B1,B2,B3,B4 brut
  class F1,F2,F3,F4,F5 modele
  class A1,A2,A3,A4,A5 analyses
  class T outil
```

</details>

Ce que fait `02_transformer.sql`, dans l'ordre (le script vide puis reconstruit le référentiel dans un ordre stable, donc avec les mêmes identifiants à chaque passage) :

![Étapes de la transformation brut vers feuxsig](images/transformation.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/transformation.png -->
```mermaid
flowchart TB
  P["1. Province<br/>reconnue par son nom OSM ou français,<br/>PROVINCE du .env, une seule exigée"]
  Z["2. Zone d'étude<br/>province + 10 km : les feux et les secours<br/>ne s'arrêtent pas à la limite"]
  C["3. Communes de la zone<br/>population lue dans les balises OSM"]
  FO["4. Forêts et maquis<br/>landuse=forest, natural=wood"]
  D["5. Douars<br/>commune calculée une fois par ST_Within"]
  R["6. Routes · 7. Casernes OSM + complément<br/>8. Plans d'eau d'au moins 1 ha"]
  FE["9. Feux : charger_feux()<br/>points de la zone, ON CONFLICT DO NOTHING"]
  Q["03_qualite.sql<br/>entités, types, SRID, invalides, vides"]
  P --> Z --> C --> FO --> D --> R --> FE --> Q
  REG["Pour chaque géométrie :<br/>ST_Transform 4326 → 32629, ST_MakeValid,<br/>type précis par en_surface, en_lignes, en_point,<br/>filtre && sur la zone servi par l'index GiST"]
  REG -.-> C & FO & D & R & FE
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  class P,Z,C,FO,D,R,FE modele
  class Q,REG outil
```

</details>

- **Une seule projection.** Toute géométrie de `feuxsig` et `analyses` est en EPSG:32629 (UTM 29 N, mètres) avec un type précis (`geometry(Point, 32629)`) : distances et surfaces se calculent directement, sans conversion.
- **Rejouable.** La table `feu` porte une contrainte d'unicité (date, heure, position, satellite) : relancer un import ou recevoir deux fois la même détection par Kafka n'ajoute rien.
- **Partitions.** `feu` est partitionnée par année (2012 à 2027) : une requête sur une saison ne lit que sa partition (mesure P1, section 10).
- **Modèle.** Le diagramme de classes est dans [modele.md](modele.md) (image [modele.png](modele.png)) ; les conversions (`en_surface`, `point_lonlat`, `heure_firms`…) sont des fonctions SQL de `01_schema.sql`, réutilisées par le flux temps réel.

## 4. Construction et principes du code

> **En bref.** Une seule commande, `scripts/construire_base.sh`, reconstruit toute la base depuis les scripts du dépôt. Chaque itération déclare ses étapes dans une fonction `etapes_itN` ; le moteur ne change jamais. Un jeu d'essai synthétique remplace les téléchargements sans toucher au reste.

![Moteur de construction de la base](images/construction.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/construction.png -->
```mermaid
flowchart TB
  A["scripts/construire_base.sh [--neuve] [itN ...]"]
  B["charger .env, exiger_base :<br/>conteneur db démarré, mot de passe accepté"]
  C{"la base BASE<br/>existe ?"}
  C1["createdb"]
  D{"--neuve ?"}
  E["DROP SCHEMA analyses, feuxsig, brut<br/>it0 ajouté en tête"]
  F["pour chaque itération demandée<br/>par défaut : toutes les fonctions etapes_itN"]
  G["etapes_itN"]
  H["sql fichier.sql<br/>une transaction, arrêt à la première erreur"]
  I["script autre.sh"]
  J{"donnees vecteur, raster ou bigdata<br/>selon JEU"}
  K["JEU=reel<br/>importer_*.sh, preparer_*.sh<br/>sur les fichiers téléchargés"]
  L["JEU=essai<br/>tests/jeu_essai/*.sql,<br/>generer_essai_med.sh"]
  A --> B --> C
  C -->|"non"| C1 --> D
  C -->|"oui"| D
  D -->|"oui"| E --> F
  D -->|"non"| F
  F --> G
  G --> H
  G --> I
  G --> J
  J -->|"reel"| K
  J -->|"essai"| L
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  classDef brut fill:#fef3c7,stroke:#b45309,color:#1e293b
  classDef err fill:#fee2e2,stroke:#b91c1c,color:#1e293b
  class A,B,C,C1,D,F,G,H,I,J outil
  class K,L brut
  class E err
```

</details>

Les étapes déclarées par chaque itération (fonctions `etapes_it0` à `etapes_it6` de [`construire_base.sh`](../scripts/construire_base.sh)) :

![Étapes de construction par itération](images/etapes_iterations.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/etapes_iterations.png -->
```mermaid
flowchart TB
  subgraph I0["It0 · socle"]
    direction LR
    a0["00_extensions.sql<br/>postgis, postgis_raster, schémas"]
  end
  subgraph I1["It1 · données"]
    direction LR
    b1["01_schema.sql"] --> b2["donnees vecteur"] --> b3["02_transformer.sql"] --> b4["03_qualite.sql"]
  end
  subgraph I2["It2 · vecteur"]
    direction LR
    c1["analyses/mesures.sql"] --> c2["index_gist.sql"] --> c3["f3_historique.sql"] --> c4["f5_douars_v1.sql"]
  end
  subgraph I3["It3 · raster"]
    direction LR
    d1["donnees raster"] --> d2["pente_vegetation.sql"] --> d3["historique.sql"] --> d4["risque.sql"] --> d5["douars.sql"] --> d6["validation.sql"]
  end
  subgraph I4["It4 · Big Data"]
    direction LR
    e1["donnees bigdata"] --> e2["executer_sedona.sh"]
  end
  subgraph I5["It5 · temps réel"]
    direction LR
    f1["temps_reel.sql"]
  end
  subgraph I6["It6 · diffusion"]
    direction LR
    g1["structure.sql"] --> g2["risque_polygones.sql"] --> g3["tuiles.sql"] --> g4["relancer pg_tileserv"] --> g5["partitions.sql"] --> g6["cluster.sql"]
  end
  I0 --> I1 --> I2 --> I3 --> I4 --> I5 --> I6
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef brut fill:#fef3c7,stroke:#b45309,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef diffusion fill:#ede9fe,stroke:#6d28d9,color:#1e293b
  class I0,I1,I2,I3,I4,I5,I6 cadre
  class b2,d1,e1 brut
  class a0,b1,b3,b4,f1 modele
  class c1,c2,c3,c4,d2,d3,d4,d5,d6,e2 analyses
  class g1,g2,g3,g4,g5,g6 diffusion
```

</details>

**Les scripts disent quoi faire, la bibliothèque sait comment.** Aucun script n'appelle `docker` ou `psql` directement : ils passent par les fonctions de [`scripts/lib/commun.sh`](../scripts/lib/commun.sh). Changer la façon d'atteindre la base (autre conteneur, autre port, base distante) ne touche que ce fichier : c'est l'inversion de dépendance appliquée à des scripts.

![Bibliothèque commune des scripts](images/bibliotheque_scripts.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/bibliotheque_scripts.png -->
```mermaid
flowchart LR
  subgraph HAUT["Scripts : quoi faire"]
    S1["construire_base.sh"]
    S2["verifier.sh<br/>controles/itN.sh"]
    S3["importer_*.sh<br/>preparer_*.sh"]
    S4["rapporter.sh"]
    S5["tester_flux.sh<br/>repeter_demo.sh"]
    S6["generer_qgis.sh"]
  end
  subgraph LIB["commun.sh : comment"]
    L1["requete, executer_sql,<br/>importer_csv"] --> L0["psql_db"]
    L3["raster_vers_base"] --> L0
    L2["gdal, connexion_ogr"]
    L4["python_flux"]
    L5["pyqgis"]
    L6["remplacer_bloc"]
  end
  subgraph BAS["Détails techniques"]
    X1["docker compose exec db psql"]
    X2["docker compose run gdal"]
    X3["raster2pgsql du poste"]
    X4[".venv Python"]
    X5["Python de QGIS"]
    X6["blocs auto de docs/*.md"]
  end
  HAUT --> LIB
  L0 --> X1
  L2 --> X2
  L3 --> X3
  L4 --> X4
  L5 --> X5
  L6 --> X6
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef brut fill:#fef3c7,stroke:#b45309,color:#1e293b
  class HAUT,LIB,BAS cadre
  class S1,S2,S3,S4,S5,S6 outil
  class L0,L1,L2,L3,L4,L5,L6 analyses
  class X1,X2,X3,X4,X5,X6 brut
```

</details>

| Principe | Où il se voit |
| --- | --- |
| Responsabilité unique (S) | un fichier SQL = une étape (schéma, transformation, qualité, chaque analyse) ; un script = une action |
| Ouvert / fermé (O) | une itération ajoute `etapes_itN` et `controles/itN.sh` sans modifier `construire_base.sh` ni `verifier.sh` ; un jeu de téléchargement ajoute une fonction `jeu_<nom>` ; un rapport ajoute `rapport_<nom>` |
| Substitution (L) | `donnees vecteur` donne les mêmes tables brutes, que la source soit réelle ou le jeu d'essai ; dans le flux Python, toute source (API, CSV, doublure de test) respecte le même port |
| Interfaces séparées (I) | ports Python étroits : `SourceDetections` (lire), `Publicateur` (publier, vider), `DepotDetections` (enregistrer) |
| Inversion de dépendance (D) | scripts → `commun.sh` ; cas d'utilisation Python → ports, adaptateurs injectés par les points d'entrée |
| DRY | fonctions SQL partagées (`mesurer`, `calculer_recurrence`, `construire_historique`, `geom_tuile`), connexion déclarée une fois, `.env` unique |

## 5. It1 · Import des données réelles

> **En bref.** `telecharger_donnees.sh` récupère et vérifie les fichiers (taille, MD5), et les trace dans `donnees/SOURCES.md`. Trois scripts d'import remplissent `brut`, la transformation produit `feuxsig`, puis le rapport qualité et 7 contrôles valident le tout.

![Chaîne d'import de It1](images/it1_import.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it1_import.png -->
```mermaid
flowchart LR
  subgraph TEL["Téléchargement"]
    G1["morocco-latest-free.shp.zip<br/>Geofabrik, MD5 vérifié"]
    G2["CSV FIRMS du Maroc<br/>VIIRS S-NPP 2012-2025"]
    G3["casernes_complement.csv<br/>versionné, source citée"]
  end
  SRC["donnees/SOURCES.md<br/>adresse, date, licence, taille"]
  TEL -.->|"tracés dans"| SRC
  BR[("brut")]
  FX[("feuxsig")]
  G1 -->|"importer_vecteur.sh<br/>ogr2ogr /vsizip/"| BR
  G2 -->|"importer_firms.sh"| BR
  G3 -->|"importer_casernes.sh"| BR
  BR -->|"02_transformer.sql"| FX
  FX -->|"03_qualite.sql"| Q["analyses.rapport_qualite"]
  Q -->|"rapporter.sh qualite"| DOC["docs/qualite.md"]
  FX -->|"verifier.sh it1"| OKC["7 critères It1"]
  FX -->|"tester_sauvegarde.sh it1"| SAV["dump restauré,<br/>mêmes chiffres"]
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef src fill:#eef2f7,stroke:#64748b,color:#1e293b
  classDef brut fill:#fef3c7,stroke:#b45309,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  class TEL cadre
  class G1,G2,G3,SRC src
  class BR brut
  class FX modele
  class Q,DOC analyses
  class OKC,SAV ok
```

</details>

- **Shapefiles lus dans le zip.** `ogr2ogr` ouvre les couches par `/vsizip/` sans décompresser 700 Mo ; le script vérifie d'abord que chaque couche est lisible.
- **CSV lus d'après leur en-tête.** `importer_csv` construit la liste des colonnes depuis la première ligne : un CSV FIRMS avec une colonne de plus ou de moins se charge sans modifier le script.
- **Casernes.** OSM n'en contient qu'une dans la zone (Larache). La seconde (Ksar El Kébir) est ajoutée dans `donnees/casernes_complement.csv`, avec sa source et la mention « position approchée » (voir [qualite.md](qualite.md)).
- **Résultat.** 1 province (2 734 km²), zone d'étude de 5 493 km², 51 communes, 1 075 douars, 416 forêts, 16 860 routes, 16 plans d'eau, 2 casernes, 3 456 détections de feu de 2012 à 2025.

## 6. It2 · Analyses vectorielles et mesures

> **En bref.** Les analyses F3 (historique) et F5 (douars exposés, version 1) sont des vues et des tables de `analyses`, servies par des index GiST. Une seule fonction, `analyses.mesurer`, mesure toutes les requêtes du projet de la même façon et alimente `docs/mesures.md`.

**La mécanique de mesure**, utilisée en It2 (sans puis avec index), en It4 (S1) et en It6 (partitions, `CLUSTER`) :

![Mécanique de mesure des requêtes](images/it2_mesure.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it2_mesure.png -->
```mermaid
sequenceDiagram
  autonumber
  participant S as mesures_index.sql
  participant M as analyses.mesurer()
  participant PG as PostgreSQL
  participant T as table analyses.mesure
  participant R as rapporter.sh mesures
  S->>PG: feu, douar, foret remises dans l'ordre de chargement (analyses.ranger)
  S->>PG: suppression des index GiST (état « sans index »)
  loop R1 à R4 (texte unique dans analyses.requete_repere)
    S->>M: mesurer('R1', 'sans index', requête)
    M->>PG: EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON), 1re exécution
    M->>PG: même EXPLAIN, 2e exécution, seule retenue
    PG-->>M: plan JSON : temps d'exécution et de planification, blocs lus, nœuds, index
    M->>T: temps, blocs, index, tables lues, volume, machine, date
  end
  S->>PG: CREATE INDEX ... USING GIST
  Note over S,T: même boucle pour l'état « avec index », puis « après CLUSTER » en It6
  R->>T: dernière mesure de chaque requête et état
  R-->>R: remplace le bloc auto:mesures de docs/mesures.md
```

</details>

| Requête repère | Sans index | Avec index GiST | Après `CLUSTER` (It6) |
| --- | --- | --- | --- |
| R1 · feux par forêt (`ST_Within`) | 1 344,4 ms · 622 300 blocs | 81,9 ms · 11 544 blocs | 26,5 ms · 11 257 blocs |
| R2 · douars à moins de 1 km d'une forêt (`ST_DWithin`) | 1 235,7 ms · 71 124 blocs | 11,1 ms · 4 084 blocs | 11,9 ms · 4 098 blocs |
| R3 · caserne la plus proche de chaque douar (KNN `<->`) | 4,8 ms | 5,0 ms (parcours séquentiel : 2 casernes) | 3,5 ms |
| R4 · douar le plus proche de chaque détection (KNN `<->`) | 1 769,1 ms · 51 900 blocs | 74,3 ms · 13 534 blocs | 73,5 ms · 11 545 blocs |

R3 et R4 posent la même question KNN. Avec deux casernes, l'optimiseur garde un parcours séquentiel, moins coûteux que l'index ; sur les 1 075 douars, il parcourt `douar_geom_gist` du rectangle le plus proche au plus lointain. Le filtre sur les rectangles englobants puis le raffinement sur la géométrie exacte, visibles dans chaque plan, sont expliqués dans [mesures.md](mesures.md#lecture--rectangles-englobants-filtre-puis-raffinement).

**Une optimisation par la géométrie : les routes coupées par les zones détectées.** Une zone détectée d'une année est l'union de centaines de tampons : un polygone de milliers de sommets. Tester chaque route contre ce polygone entier prenait plus de 10 minutes ; le découper d'abord en morceaux de 256 sommets indexés ramène le calcul à 1 seconde, avec le même résultat (54 routes en 2025).

![Optimisation des routes coupées par ST_Subdivide](images/it2_routes_coupees.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it2_routes_coupees.png -->
```mermaid
flowchart TB
  F[("feuxsig.feu")] -->|"tampon de 187 m, ST_Union par année"| Z["zones_detectees<br/>1 polygone par année, des milliers de sommets"]
  Z -->|"ST_Subdivide 256"| M["zones_detectees_morceaux<br/>petits polygones, index GiST"]
  RT[("feuxsig.route")] --> J
  M --> J["jointure route × morceaux<br/>servie par l'index"]
  J -->|"union locale des seuls morceaux touchés"| U["vue routes_zone_locale<br/>zone locale de chaque route"]
  U -->|"ST_Relate, motif T*T******"| RC["vue routes_coupees<br/>1 014 routes, matrice DE-9IM"]
  U -->|"ST_Length de ST_Intersection"| RL["vue routes_dans_zones<br/>2022 : 90,6 km de routes"]
  AV["avant : chaque route contre<br/>le polygone entier, plus de 10 min"] -.-> AP["après : 1 s,<br/>même résultat"]
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef err fill:#fee2e2,stroke:#b91c1c,color:#1e293b
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  class F,RT modele
  class Z,M,J,U,RC,RL analyses
  class AV err
  class AP ok
```

</details>

Résultats (détails dans le [rapport](rapport/rapport.md#5-analyses-vectorielles-f3-f5)) : 2022 est l'année la plus forte (9 348 ha de zones détectées) ; 61,7 % des détections tombent hors des forêts OSM ; les zones détectées de 2022 recouvrent 90,6 km de routes (204 routes, 1 % du réseau de 8 710 km) ; la distance médiane d'un douar à la forêt la plus proche est de 1 140 m, 503 douars sont à moins de 1 km d'une forêt.

## 7. It3 · Carte de risque raster

> **En bref.** Trois couches raster sur la **même grille** de 100 m, pente (P), végétation (V) et récurrence des feux (H), sont combinées pixel à pixel par `ST_MapAlgebra` : risque = arrondi(0,3 P + 0,4 V + 0,3 H), classes 1 (faible) à 4 (critique). Chaque douar reçoit la classe de son pixel et sa population à 500 m.

![Chaîne raster de la carte de risque](images/it3_raster.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it3_raster.png -->
```mermaid
flowchart TB
  subgraph E["Sources"]
    DEM["Copernicus DEM GLO-30"]
    WC["ESA WorldCover 2021"]
    WP["WorldPop 2020"]
  end
  subgraph G["Grille commune de 100 m"]
    MNT["mnt · gdalwarp -tap<br/>bilinéaire"]
    OCC["occupation<br/>classe majoritaire"]
    POP["population<br/>somme"]
  end
  FEU[("feuxsig.feu")]
  DEM --> MNT
  WC --> OCC
  WP --> POP
  MNT -->|"ST_Slope, ST_Reclass"| P["P · pente_cl"]
  OCC -->|"ST_Reclass"| V["V · vegetation_cl"]
  FEU -->|"calculer_recurrence()<br/>cellules de 1 km"| REC["recurrence_1km"]
  REC -->|"construire_historique()<br/>ST_AsRaster aligné sur P"| H["H · historique"]
  P & V & H --> CHK{"ST_SameAlignment ?"}
  CHK -->|"non"| ERRN["exception : refaire<br/>preparer_raster.sh"]
  CHK -->|"oui"| MA["ST_MapAlgebra<br/>arrondi(0,3 P + 0,4 V<br/>+ 0,3 H)"]
  MA --> RISK["analyses.risque<br/>classes 1 à 4, nodata 255"]
  RISK --> DOU["classer_douars()<br/>classe du pixel du douar"]
  POP -->|"ST_Clip 500 m, ST_SummaryStats"| DOU
  DOU --> PRIO["vue douars_prioritaires"]
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef src fill:#eef2f7,stroke:#64748b,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef err fill:#fee2e2,stroke:#b91c1c,color:#1e293b
  class E,G cadre
  class DEM,WC,WP src
  class FEU modele
  class MNT,OCC,POP,P,V,REC,H,CHK,MA,RISK,DOU,PRIO analyses
  class ERRN err
```

</details>

**Pourquoi la même grille.** `ST_MapAlgebra` combine des pixels de même position ; si une couche est décalée d'un demi-pixel, le calcul mélange des lieux différents sans erreur visible. Les trois sources passent donc par la même commande `gdalwarp` (`-tap` aligne la grille sur des multiples de 100 m), et `analyses.calculer_risque()` refuse de calculer si `ST_SameAlignment` échoue.

**Les classes**

| Classe | P · pente | V · végétation (WorldCover) | H · années avec feu dans la cellule de 1 km |
| --- | --- | --- | --- |
| 1 | moins de 10° | bâti, sol nu, zones humides, mousses, neige | aucune |
| 2 | 10° à 20° | cultures | 1 |
| 3 | 20° à 30° | prairies | 2 ou 3 |
| 4 | 30° et plus | arbres, arbustes | 4 et plus |
| sans risque | — | eau (nodata) | — |

La mer et les plans d'eau sortent en nodata 255 et non 0 : QGIS convertissait un nodata 0 en classe 1 et peignait la mer en « faible ».

![Carte de risque et douars prioritaires](rapport/images/carte_risque.png)

**Validation sur des feux jamais vus.** La carte est recalculée sans 2022, puis confrontée aux feux de 2022 situés à moins de 1 km d'une forêt :

![Validation de la carte de risque sur 2022](images/it3_validation.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it3_validation.png -->
```mermaid
flowchart LR
  subgraph S1["1 · Carte sans 2022"]
    direction TB
    A["calculer_recurrence(2022)<br/>H sans les feux de 2022"] --> B["construire_historique()<br/>calculer_risque()"] --> C["carte sans 2022"]
  end
  subgraph S2["2 · Test sur 2022"]
    direction TB
    D["valider_annee(2022)<br/>954 feux à moins de 1 km d'une forêt"] --> E["20,6 % des feux en classe 3-4<br/>pour 6,4 % de la surface"] --> F["gain = 20,6 / 6,4 = 3,2<br/>1 = pas mieux que le hasard"]
  end
  subgraph S3["3 · Carte finale"]
    direction TB
    G["calculer_recurrence()<br/>toutes les années"] --> H["carte finale"]
  end
  S1 --> S2 --> S3
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  class S1,S2,S3 cadre
  class A,B,C,D,G,H analyses
  class E,F ok
```

</details>

Répartition de la carte finale : classe 1 27,4 %, classe 2 64,3 %, classe 3 8,3 %, classe 4 62 pixels ; détails dans [validation.md](validation.md).

## 8. It4 · Big Data avec Sedona

> **En bref.** L'archive FIRMS de 22 pays du bassin méditerranéen (6,9 millions de détections) est jointe aux 879 régions Natural Earth dans Spark avec Sedona, selon trois stratégies mesurées. Sedona recalcule aussi la récurrence de la province ; le résultat, renvoyé à PostGIS par JDBC, est identique cellule par cellule à celui de It3.

![Chaîne Big Data avec Sedona](images/it4_sedona.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it4_sedona.png -->
```mermaid
flowchart TB
  subgraph IN["Entrées"]
    A1["firms_med/*.csv · 22 pays<br/>S-NPP 2012-2025, NOAA-20 2018-2025"]
    A2["Natural Earth admin-1<br/>regions_med.csv en WKT"]
  end
  subgraph SP["Spark + Sedona"]
    C1["charger_feux()<br/>6 892 056 points, 64 partitions"]
    C2["charger_regions()<br/>879 polygones"]
    J["comparer_strategies()<br/>ST_Contains(région, point)"]
    Z["lire_zone() par JDBC<br/>recurrence() en cellules de 1 km"]
  end
  subgraph PG["PostGIS"]
    T1["analyses.sedona_strategies<br/>feux_region_annee"]
    T2["analyses.recurrence_1km_sedona"]
    COH["verifier_sedona()<br/>bigdata/coherence.sql"]
    S1["même jointure dans PostGIS seul<br/>postgis_comparaison.sql (S1)"]
  end
  A1 --> C1
  A2 --> C2
  C1 & C2 --> J
  C1 --> Z
  J -->|"JDBC"| T1
  Z -->|"JDBC"| T2
  T2 --> COH
  COH --> OKC["même récurrence que It3,<br/>même couche H"]
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef src fill:#eef2f7,stroke:#64748b,color:#1e293b
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  class IN,SP,PG cadre
  class A1,A2 src
  class C1,C2,J,Z outil
  class T1,T2,COH,S1 analyses
  class OKC ok
```

</details>

**Les trois stratégies de jointure spatiale**

![Diffusion contre partitionnement spatial](images/it4_strategies.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it4_strategies.png -->
```mermaid
flowchart TB
  subgraph DIF["Diffusion · 10,9 s"]
    direction LR
    R0["879 régions<br/>et leur index"] -->|"copie"| T1["tâche 1<br/>1/64 des points"]
    R0 -->|"copie"| T2["tâche 2<br/>1/64 des points"]
    R0 -->|"copie"| T3["... tâche 64"]
  end
  subgraph PART["KDB, Quad-Tree · 127-160 s"]
    direction LR
    PTS["6,9 M points"] -->|"redistribution"| CA["cellule A"]
    PTS -->|"redistribution"| CB["cellule B"]
    REG["879 régions"] -->|"dupliquées si à cheval"| CA
    REG -->|"dupliquées si à cheval"| CB
  end
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  classDef err fill:#fee2e2,stroke:#b91c1c,color:#1e293b
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  class DIF,PART cadre
  class R0,T1,T2,T3 ok
  class PTS,REG outil
  class CA,CB err
```

</details>

| Moteur, stratégie | Temps (s, 2e exécution) | Opérateur du plan |
| --- | --- | --- |
| Sedona, diffusion des régions | 10,9 | `BroadcastIndexJoin` |
| Sedona, Quad-Tree | 127,3 | `RangeJoin` |
| Sedona, KDB-Tree | 159,9 | `RangeJoin` |
| PostGIS seul, index GiST (S1) | 19,7 | Nested Loop + Index Scan |

Les trois stratégies donnent le même total (6 851 127 détections jointes). La diffusion gagne parce que les régions tiennent en mémoire : chaque tâche les reçoit et parcourt ses points sans échange, sur les 12 fils du poste ; elle bat PostGIS seul d'un facteur 1,8, qui exécute la jointure dans un seul processus. Le partitionnement spatial paie la redistribution des points sans rien gagner sur une seule machine ; il devient utile sur un cluster ou quand le côté « polygones » est trop lourd pour être copié. Lecture complète dans [mesures.md](mesures.md#sedona-contre-postgis-it4).

## 9. It5 · Temps réel avec Kafka

> **En bref.** Un producteur publie chaque nouvelle détection FIRMS sur le topic `detections_feux` ; un consommateur l'enregistre et crée, dans la même transaction, une alerte pour chaque douar à moins de 2 km, puis seulement valide son offset. Livraison « au moins une fois » + enregistrement idempotent = chaque détection une seule fois en base, même après un arrêt brutal.

![Séquence du flux temps réel](images/it5_flux.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it5_flux.png -->
```mermaid
sequenceDiagram
  autonumber
  participant F as API FIRMS ou CSV de rejeu
  participant P as producteur.py
  participant K as Kafka, topic detections_feux
  participant C as consommateur.py
  participant DB as PostGIS
  loop toutes les 15 min (api) ou au rythme accéléré (rejeu)
    P->>F: lire les détections (24 h glissantes)
    F-->>P: détections
    P->>P: écarter les détections déjà envoyées
    P->>K: publier en JSON, clé = date d'acquisition
  end
  K->>C: message
  C->>DB: transaction : enregistrer_detection(...)
  DB->>DB: INSERT feu ... ON CONFLICT DO NOTHING
  DB->>DB: INSERT alerte pour chaque douar à moins de 2 km
  DB-->>C: nombre d'alertes, COMMIT
  C->>K: valider l'offset, après la transaction
  alt arrêt brutal avant la validation
    K->>C: même message relu au redémarrage
    C->>DB: enregistrer_detection(...)
    DB-->>C: 0 : feu déjà connu, aucune alerte en double
  else message illisible ou refusé par la base
    C->>C: journaliser, ne pas bloquer le topic
    C->>K: valider l'offset
  else base injoignable
    C-xC: erreur remontée, offset non validé, message relu plus tard
  end
```

</details>

**Le code Python en ports et adaptateurs.** Le domaine ne dépend de rien ; les cas d'utilisation ne connaissent que des ports (protocoles Python) ; Kafka, PostGIS et l'API FIRMS sont des adaptateurs branchés par les points d'entrée. Les 31 tests remplacent les adaptateurs par des doublures en mémoire : ils tournent sans Kafka ni base.

![Architecture en ports et adaptateurs du flux](images/it5_ports_adaptateurs.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it5_ports_adaptateurs.png -->
```mermaid
flowchart TB
  subgraph ENT["Points d'entrée"]
    direction TB
    PROD["producteur.py<br/>api ou rejeu"]
    CONS["consommateur.py"]
  end
  subgraph APP["Cas d'utilisation"]
    direction TB
    PUB["PublierNouvellesDetections"]
    REJ["RejouerDetections"]
    CON["ConsommerDetections"]
  end
  subgraph INFRA["Adaptateurs"]
    direction LR
    SA["SourceApiFirms, SourceCsv"]
    PK["PublicateurKafka, AbonnementKafka"]
    CJ["CodecJson"]
    DP["DepotPostgis"]
    HO["HorlogeSysteme, configuration .env"]
  end
  subgraph DOM["Domaine"]
    direction TB
    DET["Detection<br/>MessageDetection"]
    PORTS["ports : SourceDetections, Publicateur, Horloge,<br/>Abonnement, Decodeur, DepotDetections"]
    ERRS["erreurs"]
  end
  TST["tests : doublures en mémoire<br/>31 tests sans Kafka ni base"]
  ENT -->|"assemblent"| APP
  ENT -->|"assemblent"| INFRA
  APP -->|"ne connaît que les ports"| DOM
  INFRA -->|"implémente les ports"| DOM
  TST -.->|"remplacent les adaptateurs"| APP
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  classDef brut fill:#fef3c7,stroke:#b45309,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  class ENT,APP,INFRA,DOM cadre
  class PROD,CONS outil
  class SA,PK,CJ,DP,HO brut
  class PUB,REJ,CON analyses
  class DET,PORTS,ERRS modele
  class TST ok
```

</details>

**L'essai du flux** (`scripts/tester_flux.sh`) rejoue juillet 2022 deux fois et compare :

![Essai du flux en deux phases](images/it5_essai_flux.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it5_essai_flux.png -->
```mermaid
flowchart LR
  X["exporter_rejeu.sh<br/>juillet 2022 en CSV"]
  subgraph PH1["Phase 1 · sans arrêt"]
    direction TB
    V1["vider_periode()"] --> C1["consommateur démarré"] --> P1["producteur en rejeu<br/>accéléré 36 000 fois"] --> A1["attendre les 870 feux"] --> N1["noter_essai_flux()<br/>feux, alertes, latence"]
  end
  subgraph PH2["Phase 2 · arrêt brutal"]
    direction TB
    V2["vider_periode()"] --> C2["consommateur démarré"] --> P2["producteur en rejeu"] --> K2["consommateur tué<br/>au milieu du rejeu"] --> R2["consommateur relancé"] --> A2["attendre les 870 feux"] --> N2["noter_essai_flux()"]
  end
  CMP["mêmes feux : 870<br/>mêmes alertes : 2 611<br/>alertes manquantes : 0"]
  X --> PH1 --> PH2 --> CMP
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  classDef err fill:#fee2e2,stroke:#b91c1c,color:#1e293b
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  class PH1,PH2 cadre
  class X,V1,C1,P1,A1,N1,V2,C2,P2,R2,A2,N2 outil
  class K2 err
  class CMP ok
```

</details>

Latence de notre chaîne (message produit → alerte en base) : médiane 0,87 s, 95e centile 1,40 s ; 2,33 s avec l'arrêt brutal (reprise des partitions en 10 s). L'objectif était 5 minutes.

## 10. It6 · Optimisation et diffusion

> **En bref.** La carte de risque est vectorisée et découpée en petits morceaux indexés ; trois fonctions SQL `(z, x, y) → tuile MVT` sont publiées par pg_tileserv et affichées par MapLibre. QGIS lit les mêmes tables par un service PostgreSQL. Partitions et `CLUSTER` sont mesurés avec la même mécanique qu'en It2.

![Chaîne de diffusion](images/it6_diffusion.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it6_diffusion.png -->
```mermaid
flowchart LR
  RIS["analyses.risque<br/>raster 100 m"] -->|"ST_DumpAsPolygons, ST_MakeValid,<br/>ST_Union par classe,<br/>ST_Subdivide 256 sommets"| RP["analyses.risque_polygones<br/>8 408 morceaux, index GiST"]
  DE["douar + douar_exposition"]
  AA["vue alertes_actives<br/>dernières 24 h"]
  RP --> TR["tuile_risque(z, x, y)"]
  DE --> TD["tuile_douars(z, x, y)"]
  AA --> TA["tuile_alertes(z, x, y)"]
  U["emprise_tuile(), geom_tuile()<br/>écrites une seule fois"] -.-> TR & TD & TA
  TR & TD & TA -->|"ST_AsMVT"| TS["pg_tileserv :7800<br/>publie toute fonction (z, x, y) → bytea"]
  TS -->|"tuiles MVT"| WEB["web/index.html · MapLibre<br/>alertes rafraîchies toutes les 30 s"]
  DB[("feuxsig + analyses")] -->|"service PostgreSQL feuxsig"| QP["qgis/feuxsig.qgz<br/>generer_projet.py"]
  QP -->|"exporter_cartes.py"| IMG["docs/rapport/images"]
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef diffusion fill:#ede9fe,stroke:#6d28d9,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  class RIS,RP,DE,AA,TR,TD,TA,U analyses
  class TS,WEB,QP,IMG diffusion
  class DB modele
```

</details>

Ce qui se passe quand la carte affiche une tuile :

![Requête d'une tuile vectorielle](images/it6_tuile.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it6_tuile.png -->
```mermaid
sequenceDiagram
  participant N as Navigateur, MapLibre
  participant T as pg_tileserv
  participant PG as PostGIS
  N->>T: GET /analyses.tuile_risque/z/x/y.pbf
  T->>PG: SELECT analyses.tuile_risque(z, x, y)
  PG->>PG: morceaux qui touchent emprise_tuile(z, x, y), par l'index GiST
  PG->>PG: geom_tuile : EPSG:3857, grille de 4096, puis ST_AsMVT
  PG-->>T: bytea, tuile MVT
  T-->>N: tuile vectorielle
  N->>N: style par classe, info-bulle au survol
  loop toutes les 30 s
    N->>T: tuiles de tuile_alertes, rechargées
  end
```

</details>

La page lit ses tuiles directement sur pg_tileserv quand elle est ouverte sur le poste. Pour la partager (tunnel de VS Code), `web/serveur.py` sert la page et relaie `/tuiles/` vers pg_tileserv sur la même adresse : un seul port à transférer, et la page, ouverte ailleurs que sur `localhost`, passe par ce relais ([guide](guide.md#partager-la-carte-par-un-tunnel-vs-code)).

![Carte web en tuiles vectorielles](rapport/images/carte_web.png)

**Optimisations mesurées**

| Technique | Mesure | Effet |
| --- | --- | --- |
| Partitionnement par année | P1 : détections de l'été 2022 | seule `feu_2022` est lue (élagage) : 17 blocs contre 23 pour une copie non partitionnée |
| `CLUSTER` sur l'index GiST | R1 à R4 remesurées | R1 : 81,9 → 26,5 ms ; R4 : 13 534 → 11 545 blocs (−15 %) ; effet faible ailleurs, tables petites |
| Simplification d'affichage | `ST_SimplifyPreserveTopology` | forêts d'affichage : −42 % de sommets |
| Découpage | `ST_Subdivide` 256 sommets | carte de risque en 8 408 morceaux : une tuile ne lit que ce qu'elle touche |

![Élagage des partitions](images/it6_partitions.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/it6_partitions.png -->
```mermaid
flowchart LR
  Q["SELECT ... FROM feuxsig.feu<br/>WHERE date_acq entre le 1er juin<br/>et le 30 septembre 2022"] --> F["feuxsig.feu<br/>table partitionnée par année"]
  F -.->|"élaguée"| P1["feu_2012 ... feu_2021"]
  F ==>|"seule lue"| P2["feu_2022"]
  F -.->|"élaguée"| P3["feu_2023 ... feu_2027"]
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef pale fill:#f8fafc,stroke:#cbd5e1,color:#94a3b8
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  class Q,F modele
  class P1,P3 pale
  class P2 ok
```

</details>

## 11. Vérification et qualité

> **En bref.** Rien n'est déclaré « fait » sans contrôle automatique : 45 critères d'acceptation, 31 tests unitaires, un jeu d'essai qui rejoue toute la chaîne en 3 minutes, une sauvegarde restaurée et comparée, la page web contrôlée dans un vrai navigateur, le projet QGIS ouvert sur une base restaurée.

![Chaîne de vérification](images/verification.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/verification.png -->
```mermaid
flowchart TB
  M["modification d'un script"] --> E["JEU=essai construire_base.sh --neuve<br/>3 min, sans téléchargement"]
  E --> VE["verifier.sh sur le jeu d'essai"]
  VE --> R["construire_base.sh itN<br/>sur les données réelles"]
  R --> VR["verifier.sh itN"]
  VR --> RA["rapporter.sh<br/>docs/*.md régénérés depuis la base"]
  RA --> TS["tester_sauvegarde.sh<br/>dump, restauration, mêmes chiffres"]
  TS --> G["fusion dans main, tag"]
  PT["pytest : 31 tests du flux"] -.-> VE
  CAP["web/capturer.mjs<br/>page web dans Chrome ou Edge"] -.-> VR
  TQ["tester_projet_qgis.sh<br/>projet ouvert sur une base restaurée"] -.-> VR
  RD["repeter_demo.sh<br/>démo chronométrée"] -.-> G
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  class M,E,R,RA outil
  class VE,VR,TS,G,PT,CAP,TQ,RD ok
```

</details>

| Itération | Critères | Exemples |
| --- | --- | --- |
| It0 | 7 | PostGIS avec raster et protobuf, topic Kafka conforme, Sedona répond, mot de passe du `.env` accepté |
| It1 | 7 | une province, 0 géométrie invalide, une ligne par année de 2012 à 2025, relancer l'import n'ajoute rien |
| It2 | 8 | R1, R2 et R4 (KNN) passent par un index GiST après indexation, un douar à l'intérieur d'une forêt est à 0 m, chaque route coupée a une longueur dans sa zone |
| It3 | 5 | P, V et H alignés, classes 1 à 4 seulement, 3 pixels recalculés à la main |
| It4 | 7 | trois stratégies, même total ; même récurrence que It3 ; reprojection identique à moins de 1 cm ; S1 passe par l'index des points |
| It5 | 5 | aucune alerte manquante, mêmes nombres avec arrêt brutal, 95e centile sous 5 minutes |
| It6 | 6 | élagage des partitions, tuile non vide, projet QGIS ouvert, page web sans erreur |
| **Total** | **45** | `scripts/verifier.sh` |

Chaque contrôle est une ligne déclarative de `scripts/controles/itN.sh` (libellé, requête, valeur attendue), exécutée par le même moteur [`verifier.sh`](../scripts/verifier.sh).

## 12. Organisation Git

> **En bref.** Une branche par itération, fusionnée dans `main` (fusion sans avance rapide, pour garder la trace) et marquée d'un tag quand ses critères sont atteints ; les corrections suivent le même chemin.

![Historique des branches](images/historique_git.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/historique_git.png -->
```mermaid
gitGraph
  commit id: "init"
  branch it0
  commit id: "socle Docker, PostGIS"
  checkout main
  merge it0 tag: "it0"
  branch it1
  commit id: "modèle, imports, qualité"
  checkout main
  merge it1 tag: "it1"
  branch it2
  commit id: "index, F3, F5, mesures"
  checkout main
  merge it2 tag: "it2"
  branch it3
  commit id: "raster, risque, validation"
  checkout main
  merge it3 tag: "it3"
  branch it4
  commit id: "Sedona"
  checkout main
  merge it4 tag: "it4"
  branch it5
  commit id: "Kafka"
  checkout main
  merge it5 tag: "it5"
  branch it6
  commit id: "tuiles, web, QGIS"
  checkout main
  merge it6 tag: "it6 = v1.0"
  branch correctifs
  commit id: "téléchargements, mot de passe"
  checkout main
  merge correctifs tag: "v1.1"
  branch finalisation
  commit id: "données réelles, rapport"
  checkout main
  merge finalisation tag: "v1.2, v1.3"
  branch casernes
  commit id: "caserne de Ksar El Kébir"
  checkout main
  merge casernes tag: "v1.4"
```

</details>

Règles : messages de commit en français préfixés par l'itération (`it2: index GiST et mesures R1-R3`) ; aucun fichier de données, secret ou sauvegarde dans Git ; chaque téléchargement tracé dans `donnees/SOURCES.md`.

## 13. Index des images

Toutes les images de ce document sont dans [`docs/images/`](images/), prêtes pour le diaporama. Après modification d'un diagramme : `scripts/exporter_diagrammes.sh` (voir le [guide](guide.md#exporter-les-diagrammes)).

| Image | Contenu | Pour quelle diapositive |
| --- | --- | --- |
| `vue_ensemble.png` | sources, couches, traitements, diffusion | architecture générale |
| `infrastructure.png` | services Docker, profils, ports | socle technique (It0) |
| `couches_donnees.png`, `transformation.png` | `brut` → `feuxsig` → `analyses` | données et modèle (It1) |
| `construction.png`, `etapes_iterations.png`, `bibliotheque_scripts.png` | moteur de construction, SOLID | méthode et qualité du code |
| `it1_import.png` | téléchargement, import, qualité | It1 |
| `it2_mesure.png`, `it2_routes_coupees.png` | mesure des requêtes, optimisation par découpage | It2 |
| `it3_raster.png`, `it3_validation.png` | carte de risque, validation | It3 |
| `it4_sedona.png`, `it4_strategies.png` | chaîne Sedona, stratégies de jointure | It4 |
| `it5_flux.png`, `it5_ports_adaptateurs.png`, `it5_essai_flux.png` | flux Kafka, code Python, essai de panne | It5 |
| `it6_diffusion.png`, `it6_tuile.png`, `it6_partitions.png` | tuiles, carte web, partitions | It6 |
| `verification.png`, `historique_git.png` | contrôles, branches | conclusion, méthode |
| [`modele.png`](modele.png) | modèle GeoUML | modèle de données |
