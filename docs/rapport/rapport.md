# FeuxSIG — rapport de projet

Projet du module de données spatiales (ILISI3, FSTM), province de Larache. Tous les chiffres viennent de la chaîne rejouée sur les données réelles (machine : AMD Ryzen 5 5600U, 23 Go, Docker 11 Go) ; ils sont régénérés depuis la base dans [mesures.md](../mesures.md), [qualite.md](../qualite.md) et [validation.md](../validation.md). Les 45 critères d'acceptation des itérations It0 à It6 sont atteints (`scripts/verifier.sh`).

## 1. Contexte et objectif

Chaque été, les forêts et les maquis du Rif occidental brûlent, souvent près de douars isolés et loin des casernes de la Protection civile. FeuxSIG rassemble pour la province de Larache les feux détectés par satellite depuis 2012, les forêts, les douars, les routes, les casernes et les plans d'eau, et en tire trois produits : l'historique des feux (F3), une carte de risque à 100 m (F4) et la liste des douars exposés classés par priorité (F5). Une chaîne temps réel (F7) transforme chaque nouvelle détection en alertes pour les douars à moins de 2 km ; une carte web en tuiles vectorielles (F6) diffuse le tout.

## 2. Architecture

```mermaid
flowchart LR
  subgraph Sources
    OSM[OpenStreetMap<br>Geofabrik]
    FIRMS[NASA FIRMS<br>VIIRS 375 m]
    RAS[Copernicus DEM<br>WorldCover, WorldPop]
    API[API FIRMS<br>temps quasi réel]
  end
  subgraph PostGIS
    BRUT[(brut)] --> T[02_transformer.sql] --> FX[(feuxsig<br>modèle GeoUML, 32629)] --> AN[(analyses)]
  end
  OSM -->|ogr2ogr| BRUT
  FIRMS -->|copy| BRUT
  RAS -->|gdalwarp, raster2pgsql| AN
  FIRMS -->|archive du bassin| SED[Spark + Sedona] -->|JDBC| AN
  API --> PROD[producteur] --> K[[Kafka<br>detections_feux]] --> CONS[consommateur] --> FX
  AN --> TS[pg_tileserv<br>MVT] --> WEB[carte web MapLibre]
  AN --> QGIS[QGIS]
```

Le détail de chaque chaîne (services, couches, imports, raster, Sedona, Kafka, tuiles, vérification) est illustré dans [architecture.md](../architecture.md) ; l'installation et l'exécution dans [guide.md](../guide.md).

Les données suivent trois couches, sans retour en arrière : `brut` reçoit les imports tels quels, `feuxsig` le modèle propre en EPSG:32629, `analyses` tout ce qui se recalcule. Un seul script, `sql/02_transformer.sql`, passe de la première à la deuxième. Tout se reconstruit depuis une base vide par `scripts/construire_base.sh` ; un jeu d'essai synthétique (`JEU=essai`) rejoue toute la chaîne sans téléchargement.

Le code applique les principes SOLID et DRY : une bibliothèque Bash unique (`scripts/lib/commun.sh`) pour la configuration, la base et les outils ; des étapes et des contrôles déclarés par itération, sans toucher au moteur ; des fonctions SQL partagées (conversions, mesure, récurrence, risque, tuiles) ; un flux Python en ports et adaptateurs, dont les cas d'utilisation se testent sans Kafka ni base (31 tests).

## 3. Données

| Couche | Source | Volume dans la zone |
| --- | --- | --- |
| Province, communes | OpenStreetMap (Geofabrik, ODbL) | 1 province (2 734 km²), 51 communes ; zone d'étude = province + 10 km = 5 493 km² |
| Douars, forêts, routes, plans d'eau | OpenStreetMap | 1 075 douars, 416 forêts et maquis, 16 860 tronçons de route, 16 plans d'eau d'au moins 1 ha |
| Casernes | OpenStreetMap, complément manuel | 2 : Larache (OSM) et Ksar El Kébir (existence sourcée, position approchée au centre-ville) |
| Feux 2012-2025 | NASA FIRMS, VIIRS S-NPP | 3 456 détections, dont 1 052 en 2022 |
| Relief, occupation du sol, population | Copernicus DEM GLO-30, ESA WorldCover 2021, WorldPop 2020 | grille commune de 100 m, 907 × 809 pixels |
| Archive du bassin méditerranéen | FIRMS, S-NPP 2012-2025 et NOAA-20 2018-2025, 22 pays | 6 892 056 détections |

Le rapport qualité vérifie pour chaque table : 0 géométrie invalide, 0 vide, un seul SRID (32629). Toutes les sources sont tracées, avec date et licence, dans [SOURCES.md](../../donnees/SOURCES.md).

## 4. Modèle

![Modèle GeoUML du schéma feuxsig](../modele.png)

Le modèle du cahier des charges est implanté tel quel ([modele.md](../modele.md)), avec un changement : `point_eau` devient `plan_eau` (polygone et surface), car OSM décrit des lacs et des retenues. La table `feu` est partitionnée par année et porte une contrainte d'unicité qui rend tous les imports rejouables. Le schéma des résultats s'appelle `analyses` : `analyse` est un mot réservé de PostgreSQL.

Le diagramme suit GeoUML (ISO 19100) : `«FeatureType»` marque les entités géographiques, `«GeometryProperty»` leur géométrie, et les relations spatiales `«SpatialRelationship»` (en pointillés) sont distinguées des relations logiques (en trait plein, devenues des clés étrangères). Chaque relation spatiale correspond à une fonction PostGIS : `within` à `ST_Within` (feux par forêt), `dwithin 2 km` à `ST_DWithin` (alertes), `nearest` au KNN `<->` (caserne la plus proche), `crosses` à `ST_Crosses` (routes coupées).

## 5. Analyses vectorielles (F3, F5)

![Zones détectées et forêts](images/historique_feux.png)

- **Historique** : 2022 est de loin l'année la plus forte, avec 9 348 ha de zones détectées (tampons de 187 m, la moitié d'un pixel VIIRS), contre 975 à 4 047 ha les autres années. 61,7 % des détections tombent hors des forêts OSM ; d'après WorldCover, celles-ci se répartissent entre prairies (45 %), cultures (26 %, brûlages agricoles probables) et arbres ou arbustes (27 %) que la couche OSM des forêts ne contient pas. OSM sous-estime donc la végétation combustible, ce qui justifie de prendre WorldCover pour la couche V de la carte de risque.
- **Routes coupées** : 1 014 routes traversent au moins une zone détectée (1 313 couples année × route) ; toutes les matrices DE-9IM (`ST_Relate`) vérifient le motif `T*T******` de `ST_Crosses` (la route a une partie dans la zone et une partie dehors). Mesurée par `ST_Length` de `ST_Intersection`, la longueur de routes dans les zones détectées atteint 90,6 km en 2022 (204 routes), 1 % d'un réseau de 8 710 km, contre moins de 29 km les autres années ; ce sont surtout des pistes (54 km), mais 3,5 % des routes secondaires de la zone sont touchées.
- **Douars exposés** : distances par recherche KNN (`<->`) servie par les index GiST. Distance médiane à la forêt la plus proche : 1 140 m ; 503 douars sont à moins de 1 km d'une forêt.

![Douars selon la distance à la caserne](images/douars_distance_caserne.png)

La distance médiane d'un douar à la caserne la plus proche est de 31 km (41 km avec la seule caserne d'OSM). 742 douars sur 1 075 restent à plus de 20 km des secours, presque tous dans l'est de la province, loin de Larache comme de Ksar El Kébir : les premiers rangs de priorité (Beni Ratène, Menassera, à plus de 59 km) viennent de là.

## 6. Carte de risque (F4)

![Carte de risque et douars prioritaires](images/carte_risque.png)

Trois couches sur la même grille de 100 m : pente (P, `ST_Slope` puis `ST_Reclass`), combustibilité de la végétation (V, `ST_Reclass` des classes WorldCover) et récurrence des feux (H, nombre d'années avec feu par cellule de 1 km, converti en raster aligné par `ST_AsRaster`). `ST_MapAlgebra` les combine pixel à pixel : risque = arrondi(0,3 P + 0,4 V + 0,3 H). Répartition : classe 1 27,4 %, classe 2 64,3 %, classe 3 8,3 %, classe 4 62 pixels seulement (la pondération et l'arrondi rendent la classe 4 très rare). 58 douars sur 1 075 sont en classe 3 ou 4 ; chacun reçoit aussi sa population à moins de 500 m (`ST_SummaryStats` sur `ST_Clip`) et un rang de priorité.

## 7. Validation

La carte est recalculée sans 2022, puis confrontée aux 954 feux de 2022 situés à moins de 1 km d'une forêt : 20,6 % d'entre eux tombent en classe 3 ou 4, qui ne couvre que 6,4 % de la surface. Le gain est de 3,2 : la carte concentre le risque trois fois mieux que le hasard. La majorité des feux de 2022 restent toutefois en classe 2, ce qui plaide pour une pondération mieux calibrée (section 13).

## 8. Big Data avec Sedona

| Moteur, stratégie | Temps (s) | Opérateur |
| --- | --- | --- |
| Sedona, diffusion des régions | 10,9 | `BroadcastIndexJoin` |
| Sedona, Quad-Tree | 127,3 | `RangeJoin` |
| Sedona, KDB-Tree | 159,9 | `RangeJoin` |
| PostGIS indexé | 19,7 | Nested Loop + Index Scan |

Jointure des 6,9 millions de détections avec les 879 régions Natural Earth, seconde exécution. Les trois stratégies donnent le même total (6 851 127 détections jointes). La diffusion gagne : les régions tiennent en mémoire, chaque tâche les reçoit avec leur index et Spark occupe les 12 fils, d'où un facteur 1,8 sur PostGIS, qui exécute la jointure dans un seul processus. Une première mesure de PostGIS (62,8 s) passait sans l'index des points : créé dans la même transaction que l'`UPDATE` qui remplissait la géométrie, il était ignoré par l'optimiseur ; la géométrie est désormais calculée à l'import, et un contrôle vérifie le plan. Le partitionnement spatial paie la redistribution de 6,9 millions de points sans rien y gagner sur un seul poste ; il ne devient utile que sur un cluster ou avec des polygones trop lourds à diffuser. La récurrence par cellule de 1 km calculée par Sedona et renvoyée par JDBC est identique, cellule par cellule (1 234 cellules), à celle de PostGIS, et la couche H reconstruite depuis Sedona donne la même carte.

## 9. Temps réel avec Kafka

Le producteur interroge l'API FIRMS toutes les 15 minutes (ou rejoue une période passée, accélérée) et publie chaque détection en JSON sur le topic `detections_feux` ; le consommateur enregistre le feu et crée en une transaction les alertes des douars à moins de 2 km, puis valide l'offset. Le rejeu de juillet 2022 envoie 870 détections et crée 2 611 alertes. Tuer le consommateur au milieu du rejeu donne exactement les mêmes nombres, et le calcul en lot ne trouve aucune alerte manquante : livraison « au moins une fois » et enregistrement idempotent font qu'une détection est enregistrée une seule fois. Latence de notre chaîne (message produit → alerte en base) : médiane 0,87 s, 95e centile 1,40 s ; 2,33 s avec l'arrêt brutal, grâce à une reprise des partitions en 10 s.

Le mode API n'a pas tourné en direct pendant une heure : hors saison des feux, il n'aurait rien détecté dans la province, et la démonstration utilise le rejeu, comme le prévoit le plan pour ce cas. Le client de l'API FIRMS est couvert par les tests unitaires (requêtes par produit, emprise, réponses d'erreur de la clé) ; il suffit d'une clé `FIRMS_MAP_KEY` dans `.env` pour le lancer (`producteur.py api`).

## 10. Optimisations

| Couche | Mesure | Effet |
| --- | --- | --- |
| Index GiST | R1 (feux par forêt), R2 (douars à 1 km d'une forêt) | R1 : 1 344 → 82 ms, blocs lus 622 300 → 11 544 ; R2 : 1 236 → 11 ms |
| Index GiST, KNN | R4 (douar le plus proche de chaque détection, `<->`) | 1 769 → 74 ms, blocs lus 51 900 → 13 534 |
| Partitionnement | P1 : détections de l'été 2022 | seule `feu_2022` est lue ; 17 blocs au lieu de 23 pour la table non partitionnée |
| `CLUSTER` | R1 à R4 après réordonnancement | R1 : 82 → 27 ms ; R4 : 13 534 → 11 545 blocs ; effet faible sur des tables de cette taille |
| Structure | `ST_SimplifyPreserveTopology`, `ST_Subdivide` | forêts d'affichage : 56 752 → 32 672 sommets (−42 %) ; carte de risque en 8 408 morceaux de 256 sommets au plus ; routes coupées : plus de 10 min → 1 s |

R3 (caserne la plus proche) reste en parcours séquentiel : avec deux lignes dans `caserne`, lire la table coûte moins que l'index, et l'optimiseur a raison. R4 pose la même question KNN sur les 1 075 douars : l'index sert, et le temps est divisé par 24. Chaque plan montre les deux temps d'une requête spatiale : un filtre par l'index sur les rectangles englobants, puis un raffinement sur la géométrie exacte (lecture détaillée dans [mesures.md](../mesures.md)). Le temps de planification, enregistré pour chaque mesure, reste sous 2,3 ms.

Toutes les géométries sont en `geometry` dans le système projeté 32629, pas en `geography` : sur les distances douar → caserne, l'écart entre les deux est de 0,06 % en moyenne et de 0,08 % au plus (48 m sur 66 km), alors que la zone déborde un peu du fuseau UTM 29.

## 11. Diffusion

![Carte web en tuiles vectorielles](images/carte_web.png)

Trois couches publiées par pg_tileserv sous forme de fonctions MVT (risque, douars, alertes des dernières 24 heures), affichées par MapLibre et rafraîchies toutes les 30 secondes ; la tuile de risque au centre de la province au niveau 10 pèse 99 Ko. Le même contenu existe en projet QGIS (`qgis/feuxsig.qgz`, sans mot de passe : connexion par service PostgreSQL). Le contrôle de la page passe par un vrai navigateur sans fenêtre : 8 549 polygones de risque, 1 075 douars et 2 611 alertes dessinés, aucune erreur de console.

## 12. Limites

- **Casernes** : OSM n'en connaît qu'une dans toute la zone. Le centre de la Protection civile de Ksar El Kébir, dont l'existence est sourcée ([Hespress, 2024](https://www.hespress.com/1323163-1323163.html)), a été ajouté à la main au centre-ville, faute d'adresse publiée (à Larache, centre-ville et caserne sont à 316 m l'un de l'autre). D'autres unités peuvent manquer : les distances à la caserne sont un majorant, et le rang des douars de l'est est à confirmer auprès de la Protection civile.
- FIRMS détecte des points chauds de 375 m : la surface « détectée » n'est pas la surface brûlée, et une partie des détections (un quart de celles hors forêt tombent en cultures) sont des brûlages agricoles.
- La couche OSM des forêts est incomplète : 27 % des détections hors forêt OSM tombent en arbres ou arbustes selon WorldCover. Les analyses vectorielles fondées sur `feuxsig.foret` (F3, distance à la forêt) en sont affectées ; la carte de risque, fondée sur WorldCover, ne l'est pas.
- La pondération du risque est fixée a priori et validée sur une seule saison.
- Les distances sont à vol d'oiseau, pas par la route.

## 13. Pistes

- Compléter les casernes, puis calculer des distances réseau (pgRouting) entre casernes et douars.
- Calibrer la pondération sur plusieurs saisons, validation croisée année par année ; ajouter un indice de sécheresse ou la météo du jour pour une carte quotidienne.
- Consommateur et producteur en conteneurs, supervision du retard du consommateur.
