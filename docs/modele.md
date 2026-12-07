# Modèle GeoUML — schéma `feuxsig`

Le modèle reprend celui du cahier des charges, avec un seul changement : `point_eau` devient `plan_eau` (polygone et surface), car OSM décrit des lacs et des retenues. Toutes les géométries sont en EPSG:32629 (UTM 29 N) avec un type précis ; le script de référence est [`sql/01_schema.sql`](../sql/01_schema.sql).

<!-- image: modele.png -->
```mermaid
classDiagram
  direction LR
  class Province {
    <<FeatureType>>
    id_province : serial
    nom : text
    «GeometryProperty» geom : MultiPolygon
  }
  class ZoneEtude {
    <<FeatureType>>
    marge_m : real
    «GeometryProperty» geom : MultiPolygon
  }
  class Commune {
    <<FeatureType>>
    id_commune : serial
    nom : text
    population_2014 : int
    «GeometryProperty» geom : MultiPolygon
  }
  class Douar {
    <<FeatureType>>
    id_douar : serial
    nom : text
    type_lieu : text
    «GeometryProperty» geom : Point
  }
  class Foret {
    <<FeatureType>>
    id_foret : serial
    type_vegetation : text
    «GeometryProperty» geom : MultiPolygon
  }
  class Route {
    <<FeatureType>>
    id_route : serial
    type_route : text
    «GeometryProperty» geom : MultiLineString
  }
  class Caserne {
    <<FeatureType>>
    id_caserne : serial
    source : osm | manuel
    reference : text
    «GeometryProperty» geom : Point
  }
  class PlanEau {
    <<FeatureType>>
    id_plan_eau : serial
    type : text
    surface_m2 : real
    «GeometryProperty» geom : MultiPolygon
  }
  class Feu {
    <<FeatureType>>
    id_feu : bigserial
    date_acq : date
    heure_acq : time
    satellite, confiance, frp
    «GeometryProperty» geom : Point
  }
  class ZoneDetectee {
    <<FeatureType>>
    annee : int
    surface_ha : real
    «GeometryProperty» geom : MultiPolygon
  }
  class Alerte {
    distance_m : real
    date_alerte : timestamptz
    produit_le : timestamptz
  }
  Province "1" -- "0..*" Commune : contient
  Commune "1" -- "0..*" Douar : contient
  Feu "1" -- "0..*" Alerte : déclenche
  Douar "1" -- "0..*" Alerte : concerne
  ZoneEtude "1" .. "1" Province : «SpatialRelationship» contains, tampon de 10 km
  Feu "0..*" .. "0..*" Foret : «SpatialRelationship» within
  Feu "0..*" .. "0..*" Douar : «SpatialRelationship» dwithin 2 km
  Douar "0..*" .. "1" Caserne : «SpatialRelationship» nearest (KNN)
  Route "0..*" .. "0..*" ZoneDetectee : «SpatialRelationship» crosses
```

**Stéréotypes GeoUML (ISO 19100).** `«FeatureType»` marque une entité géographique : la classe devient une table qui porte une géométrie. `«GeometryProperty»` marque cette géométrie : l'attribut devient une colonne de type précis dans le système 32629, par exemple `geom GEOMETRY(Point, 32629)`. `Alerte` n'a pas de géométrie : ce n'est pas une entité géographique, mais l'association qui enregistre une relation spatiale entre un feu et un douar.

**Relations logiques et relations spatiales.** Les relations logiques, en trait plein, disent comment les objets sont liés par leur rôle : elles deviennent des clés étrangères. Les relations spatiales `«SpatialRelationship»`, en pointillés, disent comment les objets sont liés par leur position : une fonction PostGIS les calcule.

| Relation spatiale | Fonction PostGIS | Où elle est calculée |
| --- | --- | --- |
| la zone d'étude contient la province (`contains`) | `ST_Buffer(geom, 10000)` | `sql/02_transformer.sql` |
| un feu est dans une forêt (`within`) | `ST_Within` | vue `analyses.feux_par_foret` (F3), requête repère R1 |
| un feu est à moins de 2 km d'un douar (`dwithin`) | `ST_DWithin` | `feuxsig.enregistrer_detection` (It5) ; chaque couple est enregistré dans `Alerte` |
| la caserne la plus proche d'un douar (`nearest`) | `ORDER BY geom <-> d.geom LIMIT 1` (KNN) | table `analyses.douar_exposition` (F5), R3 ; de même pour la forêt, le plan d'eau et la route les plus proches |
| une route traverse une zone détectée (`crosses`) | `ST_Crosses`, matrice DE-9IM par `ST_Relate` | vue `analyses.routes_coupees` (F3) ; la longueur dans la zone (`ST_Length` de `ST_Intersection`) est dans `analyses.routes_dans_zones` |

Les deux relations logiques « contient » viennent elles aussi de la géométrie, mais elles sont calculées une seule fois puis stockées en clé étrangère : la commune d'un douar par `ST_Within`, la province d'une commune par `ST_Within` de son `ST_PointOnSurface`. `ZoneDetectee` est une entité dérivée, rangée dans le schéma `analyses` (`analyses.zones_detectees`) : pour chaque année, l'union des tampons de 187 m autour des détections.

| Table | Géométrie | Source | Règle |
| --- | --- | --- | --- |
| `province` | MultiPolygon | OSM, limite de niveau 5 | une seule ligne, choisie par `PROVINCE` |
| `zone_etude` | MultiPolygon | calculée | province + 10 km ; emprise de tous les filtres |
| `commune` | MultiPolygon | OSM, niveau 8 | `id_province` NULL dans la bande de 10 km |
| `douar` | Point | OSM, lieux `village`, `hamlet`, `locality`, `isolated_dwelling` | commune calculée une fois par `ST_Within` |
| `foret` | MultiPolygon | OSM, occupation `forest`, `scrub`, `heath` | |
| `route` | MultiLineString | OSM, routes | |
| `caserne` | Point | OSM (`fire_station`) et saisie manuelle | `reference` : `osm:<id>` ou source de la saisie |
| `plan_eau` | MultiPolygon | OSM, `water` et `reservoir` | au moins 1 ha |
| `feu` | Point | FIRMS VIIRS S-NPP | partitionnée par année ; clé unique anti-doublon |
| `alerte` | — | consommateur Kafka (It5) | douar à moins de 2 km d'une détection |

Les fonctions de `01_schema.sql` (`en_surface`, `en_lignes`, `en_point`, `point_lonlat`, `heure_firms`, `balise_osm`) portent chaque conversion une seule fois ; la transformation (It1) et le consommateur Kafka (It5) les réutilisent.

Le rendu exigé en image, [`docs/modele.png`](modele.png), est produit depuis ce diagramme par `scripts/exporter_diagrammes.sh docs/modele.md` : ce document reste la seule source du modèle.
