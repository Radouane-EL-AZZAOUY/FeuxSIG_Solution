# Rapport qualité des données

Les chiffres ci-dessous sont recalculés par `scripts/rapporter.sh qualite` après `sql/03_qualite.sql` ; les critères d'acceptation correspondants se vérifient avec `scripts/verifier.sh it1`.

## Chiffres

<!-- auto:qualite -->
Calculé le 2026-11-30 13:42 par `sql/03_qualite.sql` ; province : Larache.

| table | entites | types | srid | invalides | vides |
| --- | --- | --- | --- | --- | --- |
| caserne | 1 | POINT | 32629 | 0 | 0 |
| commune | 51 | MULTIPOLYGON | 32629 | 0 | 0 |
| douar | 1075 | POINT | 32629 | 0 | 0 |
| feu | 3456 | POINT | 32629 | 0 | 0 |
| foret | 416 | MULTIPOLYGON | 32629 | 0 | 0 |
| plan_eau | 16 | MULTIPOLYGON | 32629 | 0 | 0 |
| province | 1 | MULTIPOLYGON | 32629 | 0 | 0 |
| route | 16860 | MULTILINESTRING | 32629 | 0 | 0 |
| zone_etude | 1 | MULTIPOLYGON | 32629 | 0 | 0 |

| controle | valeur |
| --- | --- |
| douars sans commune | 0 |
| communes hors province (bande de 10 km) | 32 |
| casernes osm | 1 |
| feux 2012–2025 | 3456 |
<!-- /auto:qualite -->

## Contrôle visuel dans QGIS (T1.10)

Chaque couche est affichée sur un fond OSM ; noter ici les anomalies constatées et leur traitement.

| Couche | Anomalie | Traitement |
| --- | --- | --- |

## Signature

Rapport relu et validé par : A ☐ · B ☐
