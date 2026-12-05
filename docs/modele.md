# Modèle GeoUML — schéma `feuxsig`

Le modèle reprend celui du cahier des charges, avec un seul changement : `point_eau` devient `plan_eau` (polygone et surface), car OSM décrit des lacs et des retenues. Toutes les géométries sont en EPSG:32629 (UTM 29 N) avec un type précis ; le script de référence est [`sql/01_schema.sql`](../sql/01_schema.sql).

<!-- image: modele.png -->
```mermaid
classDiagram
  direction LR
  class Province {
    id_province : serial
    nom : text
    geom : MultiPolygon
  }
  class ZoneEtude {
    marge_m : real
    geom : MultiPolygon
  }
  class Commune {
    id_commune : serial
    nom : text
    population_2014 : int
    geom : MultiPolygon
  }
  class Douar {
    id_douar : serial
    nom : text
    type_lieu : text
    geom : Point
  }
  class Foret {
    id_foret : serial
    type_vegetation : text
    geom : MultiPolygon
  }
  class Route {
    id_route : serial
    type_route : text
    geom : MultiLineString
  }
  class Caserne {
    id_caserne : serial
    source : osm | manuel
    reference : text
    geom : Point
  }
  class PlanEau {
    id_plan_eau : serial
    type : text
    surface_m2 : real
    geom : MultiPolygon
  }
  class Feu {
    id_feu : bigserial
    date_acq : date
    heure_acq : time
    satellite, confiance, frp
    geom : Point
  }
  class Alerte {
    distance_m : real
    date_alerte : timestamptz
    produit_le : timestamptz
  }
  Province "1" -- "0..*" Commune : contient
  Province "1" -- "1" ZoneEtude : tampon de 10 km
  Commune "1" -- "0..*" Douar : contient
  Feu "1" -- "0..*" Alerte : déclenche
  Douar "1" -- "0..*" Alerte : concerne
```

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
