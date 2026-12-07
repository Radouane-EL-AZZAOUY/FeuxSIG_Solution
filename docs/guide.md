# Guide d'installation et d'exécution

Ce guide permet d'installer FeuxSIG sur un poste neuf, de le faire tourner et de préparer la démonstration. Il suppose de savoir ouvrir un terminal et lancer une commande ; tout le reste est expliqué. Pour comprendre ce que font les commandes, voir l'[architecture technique](architecture.md).

Les durées indiquées ont été mesurées sur le poste 1 (AMD Ryzen 5 5600U, 12 fils, 23 Go, Docker avec 11 Go) ; elles varient avec la machine et la connexion.

## Sommaire

1. [Choisir son parcours](#1-choisir-son-parcours)
2. [Prérequis](#2-prérequis)
3. [Installation commune](#3-installation-commune)
4. [Parcours A · Jeu d'essai, sans téléchargement](#4-parcours-a--jeu-dessai-sans-téléchargement)
5. [Parcours B · Données réelles, depuis zéro](#5-parcours-b--données-réelles-depuis-zéro)
6. [Parcours C · Restaurer la base finale](#6-parcours-c--restaurer-la-base-finale)
7. [Lancer la démonstration](#7-lancer-la-démonstration)
8. [Vérifier que tout fonctionne](#8-vérifier-que-tout-fonctionne)
9. [Aide-mémoire des commandes](#9-aide-mémoire-des-commandes)
10. [Arrêter et nettoyer](#10-arrêter-et-nettoyer)
11. [Dépannage](#11-dépannage)

## 1. Choisir son parcours

![Choisir son parcours](images/guide_parcours.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/guide_parcours.png -->
```mermaid
flowchart TB
  Q{"Que voulez-vous faire ?"}
  Q -->|"vérifier que le code marche,<br/>sans rien télécharger"| A["Parcours A · Jeu d'essai<br/>quelques minutes, base Docker seule"]
  Q -->|"refaire tout le projet<br/>sur les vraies données"| B["Parcours B · Données réelles<br/>≈ 2 h dont 1 h de téléchargements"]
  Q -->|"montrer le résultat final,<br/>préparer la démo"| C["Parcours C · Restaurer la sauvegarde<br/>≈ 15 min avec le fichier de 498 Mo"]
  A --> I["Installation commune · section 3"]
  B --> I
  C --> I
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef diffusion fill:#ede9fe,stroke:#6d28d9,color:#1e293b
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  class A ok
  class B analyses
  class C diffusion
  class Q,I outil
```

</details>

| | A · Jeu d'essai | B · Données réelles | C · Sauvegarde finale |
| --- | --- | --- | --- |
| Pour qui | vérifier le code, corriger un script | reproduire tout le projet | le binôme, la démo, le jury |
| Téléchargements | images Docker seulement | ≈ 1,8 Go de données + images | le fichier `feuxsig_final.dump` (498 Mo), transmis à part |
| Durée | 1 à 5 min (après les images Docker) | ≈ 1 h de téléchargements + ≈ 45 min de calcul | ≈ 15 min |
| Espace disque | ≈ 2 Go (≈ 15 Go avec Sedona et Kafka) | ≈ 20 Go | ≈ 6 Go |
| Résultat | base `feuxsig_essai`, données synthétiques | base `feuxsig`, province de Larache | base `feuxsig` identique à celle du poste 1 |

**Recommandation** : pour la soutenance, le parcours C sur le second poste (et le parcours A pour montrer que la chaîne se rejoue) ; le parcours B ne sert qu'à reproduire les chiffres depuis zéro.

## 2. Prérequis

| Outil | Version testée | Sert à | Nécessaire pour |
| --- | --- | --- | --- |
| [Docker Desktop](https://www.docker.com/products/docker-desktop/) (WSL 2 sous Windows) | Docker 29 | faire tourner PostgreSQL/PostGIS, GDAL, Kafka, Sedona, pg_tileserv | **tous les parcours** |
| [Git](https://git-scm.com/) avec Git Bash | 2.50 | récupérer le dépôt, lancer les scripts Bash | **tous les parcours** |
| Python | 3.11 ou plus (testé 3.13) | producteur et consommateur Kafka, tests | It5 (flux temps réel, démo) |
| [QGIS](https://qgis.org/) LTR | 3.40 | projet `qgis/feuxsig.qgz`, cartes du rapport | It6, démo |
| [Node.js](https://nodejs.org/) + Chrome ou Edge | Node 22 | contrôle de la page web, captures, export des diagrammes | It6, documentation |
| `raster2pgsql` (binaires PostGIS du poste) | PostGIS 3.5 | import des rasters | parcours B seulement (It3) |

Réglages de Docker Desktop (Settings → Resources) : **8 Go de mémoire au moins** si Sedona doit tourner (It4) ; 4 Go suffisent sinon.

`raster2pgsql` n'existe pas dans l'image Docker de PostGIS. Sous Windows, il vient avec PostgreSQL et le paquet PostGIS de Stack Builder (`C:\Program Files\PostgreSQL\17\bin`) ; sous Linux, avec le paquet `postgis` ; sous macOS, avec `brew install postgis`. Vérifier dans Git Bash : `raster2pgsql -?` doit afficher `RELEASE: 3.5…`.

Tous les autres outils (`psql`, `ogr2ogr`, `gdalwarp`, Spark, Kafka) tournent dans les conteneurs : rien d'autre à installer.

## 3. Installation commune

**Toutes les commandes se tapent dans Git Bash** (sous Windows) ou dans un terminal (Linux, macOS), à la racine du dépôt.

```bash
git clone https://github.com/Radouane-EL-AZZAOUY/FeuxSIG.git
cd FeuxSIG
cp .env.example .env
```

Ouvrir `.env` dans un éditeur et adapter quatre lignes ; garder les autres valeurs.

| Variable | Valeur à mettre | Pourquoi |
| --- | --- | --- |
| `POSTGRES_PASSWORD` | un mot de passe de votre choix | lu **une seule fois**, à la création de la base (sinon : `scripts/changer_mot_de_passe.sh`) |
| `POSTGRES_PORT` | `5432`, ou `5434` si un PostgreSQL est déjà installé sur le poste | port de la base vu du poste (QGIS, Python) |
| `PROVINCE` | `Larache` | province étudiée, telle qu'écrite dans OSM |
| `MACHINE` | par exemple `"Intel i5-1135G7, 16 Go"` | enregistré avec chaque mesure de temps |

Démarrer la base :

```bash
docker compose up -d       # télécharge l'image PostGIS (887 Mo) la première fois
docker compose ps          # la ligne db doit indiquer « healthy » après quelques secondes
```

La base `feuxsig` existe maintenant, vide. Chaque parcours la remplit à sa façon.

## 4. Parcours A · Jeu d'essai, sans téléchargement

Le jeu d'essai (`tests/jeu_essai/`) est une province synthétique de la forme de Larache, avec des pièges volontaires (nom en arabe, polygone invalide, doublons, feux hors zone). Il va dans une base à part, `feuxsig_essai` : la base réelle n'est jamais touchée.

**Version légère : la base seule, 1 minute**

```bash
JEU=essai BASE=feuxsig_essai scripts/construire_base.sh --neuve it1 it2 it3 it5 it6   # 34 s
BASE=feuxsig_essai scripts/executer_sql.sh analyses/mesures_index.sql             # mesures sans / avec index, 2 s
BASE=feuxsig_essai scripts/verifier.sh it1 it2 it3                                 # 20 contrôles OK attendus
```

**Version complète : avec Sedona et Kafka, ≈ 5 minutes** (Sedona télécharge 11,4 Go d'image la première fois)

```bash
docker compose --profile temps-reel --profile bigdata up -d
JEU=essai BASE=feuxsig_essai scripts/construire_base.sh --neuve       # It0 à It6, 3 min 20 s
BASE=feuxsig_essai scripts/executer_sql.sh analyses/mesures_index.sql
BASE=feuxsig_essai scripts/verifier.sh it0 it1 it2 it3 it4
```

Le contrôle 5 de It0 cherche aussi `raster2pgsql` sur le poste : sans lui, ce seul contrôle échoue (l'outil ne sert qu'au parcours B).

Le flux temps réel et la carte web se testent sur le jeu d'essai comme sur les données réelles (sections 5.5 et 5.6), en gardant le préfixe `BASE=feuxsig_essai` et en démarrant pg_tileserv avec `TUILES_BASE=feuxsig_essai docker compose --profile web up -d`.

## 5. Parcours B · Données réelles, depuis zéro

Une seule contrainte d'ordre : les tuiles raster se choisissent d'après la zone d'étude, qui n'existe qu'après It1. Le schéma ci-dessous donne l'enchaînement ; `firms_med` (l'archive du bassin, longue à télécharger) peut tourner dans un second terminal pendant It1 à It3.

![Ordre des étapes du parcours B](images/guide_ordre.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/guide_ordre.png -->
```mermaid
flowchart TB
  D1["1 · telecharger_donnees.sh osm firms ne<br/>≈ 760 Mo"] --> C1["2 · construire_base.sh it0 it1 it2<br/>It1 : 5 min · la zone d'étude existe"]
  D0["telecharger_donnees.sh firms_med<br/>518 Mo, en parallèle"]
  C1 --> D2["3 · telecharger_donnees.sh raster<br/>≈ 520 Mo, 5 min"]
  D2 --> C3["4 · construire_base.sh it3<br/>≈ 1 min"]
  C3 --> C4["5 · profil bigdata<br/>construire_base.sh it4 · ≈ 25 min"]
  D0 -.-> C4
  C4 --> C5["6 · profil temps-reel, .venv<br/>construire_base.sh it5, tester_flux.sh · ≈ 3 min"]
  C5 --> C6["7 · profil web<br/>construire_base.sh it6, generer_qgis.sh"]
  C6 --> V["8 · verifier.sh<br/>45 critères"]
  classDef src fill:#eef2f7,stroke:#64748b,color:#1e293b
  classDef analyses fill:#dbeafe,stroke:#1d4ed8,color:#1e293b
  classDef ok fill:#ecfccb,stroke:#4d7c0f,color:#1e293b
  class D0,D1,D2 src
  class C1,C3,C4,C5,C6 analyses
  class V ok
```

</details>

### 5.1 Télécharger les données vecteur et les feux

```bash
scripts/telecharger_donnees.sh osm firms ne      # Geofabrik Maroc (≈ 740 Mo), FIRMS Maroc (3 Mo), Natural Earth (15 Mo)
scripts/telecharger_donnees.sh firms_med         # dans un second terminal : 22 pays, 518 Mo (≈ 16 min pour NOAA-20 seul)
```

Chaque fichier est vérifié (taille annoncée par le serveur, somme MD5 pour Geofabrik) et tracé dans `donnees/SOURCES.md`. Un téléchargement interrompu reprend où il s'était arrêté : relancer la même commande.

### 5.2 Construire It0 à It2

```bash
scripts/construire_base.sh it0 it1 it2           # It1 : 5 min 20 s, It2 : quelques minutes
scripts/executer_sql.sh analyses/mesures_index.sql   # R1 à R4 sans puis avec index
scripts/verifier.sh it1 it2                      # 15 contrôles
```

### 5.3 Rasters et carte de risque (It3)

```bash
scripts/telecharger_donnees.sh raster            # Copernicus DEM, WorldCover, WorldPop : ≈ 520 Mo, 5 min
scripts/construire_base.sh it3                   # 1 min 10 s
scripts/verifier.sh it3
```

### 5.4 Big Data avec Sedona (It4)

```bash
docker compose --profile bigdata up -d           # image de 11,4 Go la première fois ; JupyterLab : http://localhost:8888
scripts/construire_base.sh it4                   # ≈ 25 min sur 6,9 millions de détections
scripts/verifier.sh it4
```

Pendant le calcul, l'interface Spark (http://localhost:4040) montre les étapes en cours. Le notebook `sedona/01_recurrence.ipynb` déroule les mêmes fonctions pas à pas dans JupyterLab.

### 5.5 Temps réel avec Kafka (It5)

```bash
py -3 -m venv .venv                              # Linux, macOS : python3 -m venv .venv
.venv/Scripts/pip install -r kafka/requirements.txt    # Linux, macOS : .venv/bin/pip
docker compose --profile temps-reel up -d        # Kafka et création du topic detections_feux
scripts/construire_base.sh it5
scripts/tester_flux.sh                           # rejeu de juillet 2022, sans puis avec arrêt brutal : 2 à 3 min
scripts/verifier.sh it5
(cd kafka && ../.venv/Scripts/python -m pytest -q)     # 31 tests, sans Kafka ni base
```

Toujours lancer le Python du projet (`.venv/Scripts/python` sous Windows, `.venv/bin/python` ailleurs) : la commande `python` seule peut lancer celui de QGIS, qui n'a pas les bibliothèques du projet.

### 5.6 Optimisation et diffusion (It6)

```bash
docker compose --profile web up -d               # pg_tileserv : http://localhost:7800
scripts/construire_base.sh it6                   # carte vectorisée, fonctions de tuiles, partitions, CLUSTER
scripts/configurer_service_pg.sh                 # service PostgreSQL « feuxsig » pour QGIS (une fois par poste)
scripts/generer_qgis.sh                          # projet QGIS, styles et cartes du rapport, avec le Python de QGIS
scripts/verifier.sh                              # les 45 critères
scripts/rapporter.sh qualite mesures validation sedona latence   # documents de docs/ régénérés depuis la base
scripts/tester_sauvegarde.sh feuxsig_final       # sauvegarde finale, restaurée et comparée : 3 min 30 s
```

Le fichier `sauvegardes/feuxsig_final.dump` produit par la dernière commande est celui du parcours C.

## 6. Parcours C · Restaurer la base finale

Le fichier `feuxsig_final.dump` (498 Mo) n'est pas dans Git : il se transmet à part (clé USB, Drive). La version à jour a été produite le 7 décembre 2026 ; elle contient les deux casernes, la requête repère R4, les routes dans les zones détectées et la mesure S1 corrigée. Une sauvegarde plus ancienne ferait échouer les contrôles ajoutés depuis : la régénérer avec `scripts/tester_sauvegarde.sh feuxsig_final`.

```bash
mkdir -p sauvegardes
# copier feuxsig_final.dump dans sauvegardes/
scripts/restaurer.sh feuxsig_final feuxsig --remplacer    # 1 min 15 s ; remplace la base feuxsig (vide après l'installation)
scripts/verifier.sh it1 it2 it3 it4 it5                   # 32 contrôles OK, sans démarrer Sedona ni Kafka
```

> ⚠️ `--remplacer` supprime la base `feuxsig` existante. Sur un poste neuf, elle est vide ; sur le poste 1, ne pas lancer cette commande sans raison.

Ensuite, selon ce qu'on veut montrer :

```bash
docker compose --profile web up -d               # carte web (section 7)
scripts/configurer_service_pg.sh                 # QGIS : ouvrir ensuite qgis/feuxsig.qgz
py -3 -m venv .venv && .venv/Scripts/pip install -r kafka/requirements.txt   # flux Kafka pour la démo
docker compose --profile temps-reel up -d
scripts/verifier.sh it6                          # tuiles, projet QGIS, page web
```

`scripts/tester_projet_qgis.sh` rejoue exactement cette situation (sauvegarde restaurée dans une base à part, projet QGIS ouvert, chaque couche vérifiée), puis supprime la copie.

## 7. Lancer la démonstration

Le scénario complet, minute par minute, est dans [demo.md](demo.md). Préparation, avant l'arrivée du jury :

```bash
docker compose --profile temps-reel --profile bigdata --profile web up -d
scripts/repeter_demo.sh                                    # répétition technique chronométrée (≈ 1 min 20 s), avant tout le reste
.venv/Scripts/python web/serveur.py                        # terminal 1 : carte sur http://localhost:8081, à laisser ouvert
.venv/Scripts/python kafka/consommateur.py                 # terminal 2 : reçoit les détections pendant toute la démo
```

`repeter_demo.sh` lance et arrête son propre consommateur : le lancer avant le consommateur de la démo, sinon les deux se partagent les messages. Le rejeu de la démo (terminal 3) et la préparation de son fichier sont décrits dans [demo.md](demo.md).

![Ce qui tourne pendant la démonstration](images/guide_demo.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/guide_demo.png -->
```mermaid
flowchart LR
  subgraph T1["Terminal 1"]
    W["web/serveur.py :8081<br/>page et relais des tuiles"]
  end
  subgraph T2["Terminal 2"]
    CO["consommateur.py<br/>attend les messages"]
  end
  subgraph T3["Terminal 3"]
    PR["producteur.py rejeu<br/>donnees/rejeu_demo.csv"]
  end
  K[["Kafka<br/>detections_feux"]]
  DB[("PostGIS<br/>feuxsig")]
  TS["pg_tileserv :7800"]
  NAV["Navigateur<br/>carte web"]
  QG["QGIS<br/>qgis/feuxsig.qgz"]
  PR --> K --> CO --> DB
  DB --> TS --> NAV
  W --> NAV
  DB --> QG
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef diffusion fill:#ede9fe,stroke:#6d28d9,color:#1e293b
  classDef cadre fill:#f8fafc,stroke:#94a3b8,color:#1e293b
  class T1,T2,T3 cadre
  class W,CO,PR,K outil
  class DB modele
  class TS,NAV,QG diffusion
```

</details>

Pendant la démo, une détection rejouée apparaît comme alerte sur la carte au rafraîchissement suivant (30 s). Si Internet manque, le fond OSM de la carte ne se charge pas : les captures de secours sont dans `docs/rapport/images/`.

| Adresse | Contenu |
| --- | --- |
| http://localhost:8081 | carte web (risque, douars, alertes des dernières 24 h) |
| http://localhost:7800 | catalogue pg_tileserv : couches publiées |
| http://localhost:8888 | JupyterLab, notebooks Sedona |
| http://localhost:4040 | interface Spark, pendant un calcul Sedona |

### Partager la carte par un tunnel (VS Code)

Pour montrer la carte à quelqu'un qui n'est pas sur le poste, sans rien installer chez lui :

1. Lancer la carte avec `web/serveur.py` (et non `python -m http.server`) : il sert la page **et** relaie les tuiles de pg_tileserv sur la même adresse, sous `/tuiles/`.
2. Dans VS Code, panneau **Ports** : transférer le port **8081** seulement, puis clic droit → *Port Visibility* → **Public** (en *Private*, seul votre compte peut ouvrir le lien).
3. Envoyer l'adresse transférée (`https://….devtunnels.ms`). Le visiteur clique une fois sur *Continue* (page d'avertissement de Microsoft), puis voit la carte complète.

![Partage de la carte par un tunnel](images/guide_tunnel.png)

<details><summary>Source Mermaid du diagramme</summary>

<!-- image: images/guide_tunnel.png -->
```mermaid
flowchart LR
  V["Navigateur du visiteur"] -->|"https"| T["Tunnel VS Code<br/>…-8081.devtunnels.ms"]
  T --> S["web/serveur.py :8081"]
  S -->|"/ : la page"| P["web/index.html"]
  S -->|"/tuiles/… : relais"| TS["pg_tileserv :7800"]
  TS --> DB[("PostGIS")]
  V -->|"fond de carte, avec l'origine<br/>de la page en Referer"| OSM["tile.openstreetmap.org"]
  classDef outil fill:#f1f5f9,stroke:#475569,color:#1e293b
  classDef diffusion fill:#ede9fe,stroke:#6d28d9,color:#1e293b
  classDef modele fill:#dcfce7,stroke:#15803d,color:#1e293b
  classDef src fill:#eef2f7,stroke:#64748b,color:#1e293b
  class V,P diffusion
  class T,S outil
  class TS diffusion
  class DB modele
  class OSM src
```

</details>

Pourquoi ces deux précautions :

- **Les données.** En local, la page lit ses tuiles sur `http://localhost:7800` ; chez le visiteur, `localhost` est son propre ordinateur, où pg_tileserv n'existe pas. Ouverte ailleurs que sur `localhost`, la page demande donc ses tuiles à `/tuiles/` sur la même adresse, que `web/serveur.py` relaie.
- **Le fond de carte.** Le tunnel ajoute l'en-tête `Referrer-Policy: same-origin`, qui supprime le `Referer` des requêtes vers les autres sites ; les serveurs d'OpenStreetMap refusent alors chaque tuile (« Access blocked », [règles d'usage](https://operations.osmfoundation.org/policies/tiles/)). La page fixe sa propre politique (`<meta name="referrer">`) et n'envoie que son origine, ce qu'OSM accepte.

Tant que le port est public, toute personne qui a le lien voit la carte : retirer le transfert (clic droit → *Stop Forwarding Port*) après la présentation.

## 8. Vérifier que tout fonctionne

| Commande | Ce qu'elle vérifie | Résultat attendu |
| --- | --- | --- |
| `scripts/verifier.sh` | les 45 critères d'acceptation de It0 à It6 | `45 contrôle(s) OK, 0 en échec` |
| `scripts/verifier.sh it3` | une seule itération | les contrôles de It3 |
| `(cd kafka && ../.venv/Scripts/python -m pytest -q)` | le code Python du flux | `31 passed` |
| `scripts/tester_sauvegarde.sh it3` | une sauvegarde se restaure à l'identique | « restauration conforme » |
| `scripts/tester_projet_qgis.sh` | le projet QGIS s'ouvre sur une base restaurée | chaque couche contient des données |
| `scripts/exporter_diagrammes.sh` | la syntaxe de tous les diagrammes de `docs/` | `27 diagramme(s) exporté(s)` |

Un contrôle qui demande un service arrêté (Kafka, Sedona, pg_tileserv) échoue avec son message ; les autres continuent. Il suffit de démarrer le service et de relancer.

## 9. Aide-mémoire des commandes

| Commande | Rôle | Durée mesurée |
| --- | --- | --- |
| `scripts/construire_base.sh [--neuve] [itN …]` | reconstruit la base depuis les scripts (toutes les itérations par défaut) | It1 : 5 min 20 s, It3 : 1 min 10 s, It4 : ≈ 25 min |
| `scripts/verifier.sh [itN …]` | critères d'acceptation | moins d'1 min sans It6 |
| `scripts/telecharger_donnees.sh <jeux>` | jeux `osm`, `firms`, `raster`, `firms_med`, `ne` | de quelques secondes à 16 min |
| `scripts/executer_sql.sh <fichier>` | exécute un script de `sql/` en une transaction | — |
| `scripts/rapporter.sh <rapports>` | met à jour les tableaux de `docs/` (`qualite`, `mesures`, `validation`, `sedona`, `latence`) | quelques secondes |
| `scripts/tester_flux.sh` | essai du flux Kafka avec arrêt brutal | 2 à 3 min |
| `scripts/repeter_demo.sh` | répétition technique de la démo | ≈ 1 min 20 s |
| `scripts/sauvegarder.sh <nom>` · `scripts/restaurer.sh <nom> <base> [--remplacer]` | sauvegarde et restauration (`sauvegardes/<nom>.dump`) | 3 min 30 s aller-retour pour la base finale |
| `scripts/generer_qgis.sh` | projet QGIS, styles, cartes du rapport | — |
| `scripts/changer_mot_de_passe.sh` | applique le mot de passe du `.env` à la base | quelques secondes |
| `scripts/exporter_diagrammes.sh [document]` | exporte les diagrammes Mermaid en PNG | ≈ 1 min pour tous |

Préfixes utiles : `BASE=<base>` vise une autre base que celle du `.env` ; `JEU=essai` prend le jeu d'essai au lieu des fichiers téléchargés.

### Exporter les diagrammes

Les diagrammes de [architecture.md](architecture.md), de ce guide et de [modele.md](modele.md) sont écrits en Mermaid. Après en avoir modifié un :

```bash
scripts/exporter_diagrammes.sh                          # tous les documents de docs/
scripts/exporter_diagrammes.sh docs/architecture.md     # un seul
```

Chaque bloc précédé d'un commentaire `image:` est dessiné par un vrai navigateur (Node 22 et Chrome ou Edge, accès Internet pour charger Mermaid) et enregistré en PNG, à double résolution pour les diapositives. Un diagramme mal écrit fait échouer l'export avec le message de Mermaid (ligne et cause), et l'ancienne image est gardée.

## 10. Arrêter et nettoyer

```bash
docker compose --profile temps-reel --profile bigdata --profile web stop   # arrête tout, garde les données
docker compose --profile temps-reel --profile bigdata --profile web up -d  # redémarre
docker compose exec -T db dropdb -U feuxsig feuxsig_essai                  # supprime la base du jeu d'essai
```

> ⚠️ `docker compose down -v` supprime aussi le volume `pgdata`, donc **toute la base** (≈ 4 Go avec les données réelles). Il faut ensuite la reconstruire (parcours B) ou la restaurer (parcours C).

Docker Desktop ne démarre pas toujours avec Windows : après un redémarrage du poste, le lancer, attendre qu'il soit prêt, puis `docker compose up -d`.

## 11. Dépannage

| Symptôme | Cause | Solution |
| --- | --- | --- |
| `.env absent : cp .env.example .env` | configuration non créée | section 3 |
| `failed to connect to the docker API` | Docker Desktop n'est pas démarré | le lancer, attendre « Engine running », relancer la commande |
| `Ports are not available` ou `address already in use` au démarrage de `db` | un PostgreSQL du poste occupe déjà le port | `POSTGRES_PORT=5434` dans `.env`, puis `docker compose up -d` |
| `password authentication failed for user "feuxsig"` | mot de passe changé dans `.env` après la création du volume | `scripts/changer_mot_de_passe.sh` |
| `zone d'étude absente` pendant `telecharger_donnees.sh raster` | It1 n'est pas encore construite | `scripts/construire_base.sh it0 it1`, puis relancer le téléchargement (les autres jeux ne sont pas bloqués) |
| `Unable to open datasource /vsizip/…` | archive OSM incomplète | relancer `scripts/telecharger_donnees.sh osm` : la taille et la somme MD5 sont vérifiées, le téléchargement reprend |
| `raster2pgsql absent du poste` | binaires PostGIS non installés ou hors du `PATH` | section 2 ; sous Git Bash : `export PATH="/c/Program Files/PostgreSQL/17/bin:$PATH"` |
| Chemins transformés en `C:/Program Files/Git/sql/…` | commande `docker` tapée à la main dans Git Bash | passer par les scripts, ou préfixer la commande par `MSYS_NO_PATHCONV=1` |
| `ModuleNotFoundError` (confluent_kafka, psycopg) | `python` lance un autre interpréteur (souvent celui de QGIS) | utiliser `.venv/Scripts/python` (Windows) ou `.venv/bin/python` |
| Sedona s'arrête, `OutOfMemoryError` ou conteneur tué | mémoire de Docker insuffisante | 8 Go au moins dans Docker Desktop ; ajuster `SEDONA_DRIVER_MEM` et `SEDONA_EXECUTOR_MEM` dans `.env` |
| Après un arrêt brutal, le consommateur ne reçoit rien pendant quelques secondes | Kafka attend la fin de l'ancienne session (10 s) | patienter : les messages non validés sont relus |
| http://localhost:8081 affiche « EDB Postgres · Server is up and running » ou une autre page | le port est déjà pris par un autre serveur (l'Apache installé avec PostgreSQL d'EDB occupe souvent 8080) | servir la carte sur un port libre : `.venv/Scripts/python web/serveur.py 8082`, puis http://localhost:8082 |
| Carte web vide ou couches absentes du catalogue http://localhost:7800 | pg_tileserv démarré avant `construire_base.sh it6` (il ne lit le catalogue qu'au démarrage), ou autre base | `docker compose --profile web restart tuiles` ; pour le jeu d'essai, `TUILES_BASE=feuxsig_essai` |
| QGIS demande un mot de passe, couches « indisponibles » | service PostgreSQL non déclaré sur ce poste | `scripts/configurer_service_pg.sh`, puis redémarrer QGIS |
| `Python de QGIS introuvable` | QGIS installé ailleurs que `C:\Program Files\QGIS*` | `export QGIS_PYTHON="<chemin>/python-qgis-ltr.bat"` (ou `python3` de QGIS) |
| `aucun navigateur Chrome ou Edge trouvé` | navigateur installé ailleurs | `export NAVIGATEUR="<chemin du navigateur>"` |
| `la base feuxsig existe : ajouter --remplacer` | restauration sur une base existante | vérifier qu'on peut l'écraser, puis ajouter `--remplacer` |
| Carte partagée par un tunnel : fond couvert de « Access blocked » (OpenStreetMap) | page d'une version antérieure : le tunnel supprime le `Referer` | mettre à jour le dépôt ; le visiteur recharge la page sans cache (Ctrl+Maj+R) |
| Carte partagée par un tunnel : fond visible, mais ni risque ni douars | la carte est servie par `python -m http.server`, qui ne relaie pas les tuiles | arrêter ce serveur (Ctrl+C) et lancer `.venv/Scripts/python web/serveur.py` |
| Un diagramme ne s'exporte pas : `Parse error on line N` | erreur de syntaxe Mermaid | corriger la ligne indiquée (guillemets autour des libellés, pas de `;` ni de `#` dedans) |
