# FeuxSIG — rapport de projet

Projet du module de données spatiales (ILISI3, FSTM). Les chiffres cités renvoient aux documents régénérés depuis la base : [mesures](../mesures.md), [qualité](../qualite.md), [validation](../validation.md). Ils sont à reporter ici une fois la chaîne rejouée sur les données réelles de la province retenue.

## 1. Contexte et objectif

Chaque été, les forêts et les maquis du Rif occidental brûlent, souvent à proximité de douars isolés et loin des casernes de la protection civile. FeuxSIG rassemble, pour une province (Larache ou Chefchaouen), les feux détectés par satellite depuis 2012, les forêts, les douars, les routes, les casernes et les plans d'eau, et en tire trois produits : l'historique des feux (F3), une carte de risque à 100 m (F4) et la liste des douars exposés classés par priorité (F5). Une chaîne temps réel (F7) transforme chaque nouvelle détection en alertes pour les douars proches ; une carte web (F6) diffuse le tout.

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

Les données suivent trois couches, sans retour en arrière : `brut` reçoit les imports tels quels, `feuxsig` le modèle propre en EPSG:32629, `analyses` tout ce qui se recalcule. Un seul script, `sql/02_transformer.sql`, passe de la première à la deuxième. Tout se reconstruit depuis une base vide par `scripts/construire_base.sh`, et les critères d'acceptation de chaque itération se vérifient par `scripts/verifier.sh`.

Le code applique les principes SOLID et DRY : une bibliothèque Bash unique (`scripts/lib/commun.sh`) pour la configuration, la base et les outils ; des étapes et des contrôles déclarés par itération, sans toucher au moteur ; des fonctions SQL partagées (conversions, mesure, récurrence, risque) ; un flux Python en ports et adaptateurs, dont les cas d'utilisation se testent sans Kafka ni base.

## 3. Données

| Couche | Source | Traitement |
| --- | --- | --- |
| Limites, forêts, douars, routes, casernes, plans d'eau | OpenStreetMap (Geofabrik, ODbL) | filtres de classes, `ST_MakeValid`, reprojection, zone = province + 10 km |
| Feux 2012-2025 | NASA FIRMS, VIIRS S-NPP | reprojection, anti-doublon, partition par année |
| Relief, occupation du sol, population | Copernicus DEM GLO-30, ESA WorldCover 2021, WorldPop 2020 | grille commune de 100 m |
| Archive du bassin méditerranéen | FIRMS, 22 pays | Sedona |

Le rapport qualité ([qualite.md](../qualite.md)) vérifie pour chaque table : aucune géométrie invalide ou vide, un seul SRID (32629). Les casernes absentes d'OSM sont complétées à la main, avec leur source.

## 4. Modèle

Le modèle GeoUML du cahier des charges est implanté tel quel ([modele.md](../modele.md)), avec un changement : `point_eau` devient `plan_eau` (polygone et surface), car OSM décrit des lacs et des retenues. La table `feu` est partitionnée par année et porte une contrainte d'unicité qui rend tous les imports rejouables. Le schéma des résultats s'appelle `analyses` : `analyse` est un mot réservé de PostgreSQL.

## 5. Analyses vectorielles (F3, F5)

- Feux par forêt (`ST_Within`), part des détections hors forêt, zones détectées par année (union de tampons de 187 m, la moitié d'un pixel VIIRS).
- Routes coupées : `ST_Crosses` entre routes et zones détectées ; la matrice DE-9IM d'un cas (`ST_Relate`) montre l'intérieur de la route à la fois dans la zone et hors d'elle.
- Douars exposés : distance à la forêt, à la caserne, au plan d'eau et à la route les plus proches, par recherche KNN (`<->`) servie par les index GiST.

Les index GiST divisent le temps de la requête R1 (feux par forêt) par un facteur que [mesures.md](../mesures.md) donne pour la machine utilisée ; les plans passent de `Seq Scan` à `Index Scan`.

## 6. Carte de risque (F4)

Trois couches sur la même grille : pente (P, `ST_Slope` puis `ST_Reclass`), combustibilité de la végétation (V, `ST_Reclass` des classes WorldCover) et récurrence des feux (H, nombre d'années avec feu par cellule de 1 km, converti en raster aligné par `ST_AsRaster`). `ST_MapAlgebra` les combine pixel à pixel : risque = arrondi(0,3 P + 0,4 V + 0,3 H), en quatre classes. Chaque douar reçoit sa classe (`ST_Value`), sa population à moins de 500 m (`ST_SummaryStats` sur `ST_Clip`) et un rang de priorité (classe, éloignement des secours, population).

## 7. Validation

La carte est recalculée sans 2022 puis confrontée aux feux de 2022 situés à moins de 1 km d'une forêt : on compare la part de ces feux tombant en classe 3 ou 4 à la part de surface classée 3 ou 4. Le rapport des deux, le gain, est donné dans [validation.md](../validation.md) ; un gain nettement supérieur à 1 signifie que la carte concentre bien le risque.

## 8. Big Data avec Sedona

L'archive VIIRS des 22 pays du bassin (plusieurs millions de détections) est jointe aux régions Natural Earth avec trois stratégies : diffusion des régions (`BroadcastIndexJoin`), puis partitionnement spatial KDB-Tree et Quad-Tree (`RangeJoin`). Les trois donnent le même total. La récurrence par cellule de 1 km sur la zone, calculée par Sedona et renvoyée dans PostGIS par JDBC, est identique cellule par cellule à celle de PostGIS, et la couche H reconstruite depuis Sedona donne la même carte. Sur une seule machine, Sedona n'écrase pas PostGIS indexé : Spark paie un coût fixe que seul un volume plus grand ou un cluster amortit ([mesures.md](../mesures.md)).

## 9. Temps réel avec Kafka

Le producteur interroge l'API FIRMS toutes les 15 minutes (ou rejoue une période passée, accélérée), publie chaque nouvelle détection en JSON sur le topic `detections_feux` ; le consommateur l'enregistre et crée en une transaction les alertes des douars à moins de 2 km, puis valide l'offset. Livraison « au moins une fois » et enregistrement idempotent donnent une détection une seule fois en base : l'essai qui tue le consommateur au milieu du rejeu de juillet 2022 retrouve exactement les mêmes feux et alertes qu'un rejeu sans interruption, et le calcul en lot ne trouve aucune alerte manquante. La latence de notre chaîne reste de l'ordre de la seconde, loin de l'objectif de 5 minutes.

## 10. Optimisations

| Couche | Mesure | Effet |
| --- | --- | --- |
| Index GiST | R1 à R3 sans puis avec index | temps et blocs lus dans [mesures.md](../mesures.md) |
| Partitionnement | P1 : été 2022 | seule `feu_2022` est lue (élagage) |
| `CLUSTER` | R1 à R3 après réordonnancement | moins de blocs lus ; l'effet grandit avec le volume |
| Structure | forêts simplifiées, carte de risque découpée (`ST_Subdivide`) | tuiles plus légères et plus rapides |

## 11. Limites

- FIRMS détecte des points chauds de 375 m : la surface « détectée » n'est pas la surface brûlée, et une partie des détections hors forêt sont des brûlages agricoles.
- OSM est incomplet (maquis, casernes) ; WorldCover le complète pour la végétation, une saisie manuelle pour les casernes.
- La pondération du risque est fixée a priori et validée sur une seule saison.
- La distance aux casernes est à vol d'oiseau, pas par la route.

## 12. Pistes

- Distances réseau (pgRouting) entre casernes et douars.
- Pondération apprise sur plusieurs saisons, validation croisée année par année.
- Indice de sécheresse ou météo du jour dans le risque, pour une carte quotidienne.
- Consommateur et producteur en conteneurs, supervision du retard du consommateur (lag).
