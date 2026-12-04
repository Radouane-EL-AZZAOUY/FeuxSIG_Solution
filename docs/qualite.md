# Rapport qualité des données

Les chiffres ci-dessous sont recalculés par `scripts/rapporter.sh qualite` après `sql/03_qualite.sql` ; les critères d'acceptation correspondants se vérifient avec `scripts/verifier.sh it1`.

## Chiffres

<!-- auto:qualite -->
Calculé le 2026-12-03 19:51 par `sql/03_qualite.sql` ; province : Larache.

| table | entites | types | srid | invalides | vides |
| --- | --- | --- | --- | --- | --- |
| caserne | 2 | POINT | 32629 | 0 | 0 |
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
| casernes manuel | 1 |
| feux 2012–2025 | 3456 |
<!-- /auto:qualite -->

## Contrôle visuel dans QGIS (T1.10)

Chaque couche est affichée sur un fond OSM ; noter ici les anomalies constatées et leur traitement.

| Couche | Anomalie | Traitement |
| --- | --- | --- |
| Casernes | Une seule caserne dans OSM pour toute la zone (Larache ville) : ni les POI Geofabrik, ni le `.pbf` complet (`amenity=fire_station`, `emergency=*`, noms « Protection civile »), ni OSM en direct (Overpass, 3 décembre 2026), ni Overture Maps (lieux, version 2026-11-18 : aucune catégorie de secours dans la zone) n'en contiennent d'autre. Un centre de la Protection civile existe pourtant à Ksar El Kébir ([Hespress, 2024](https://www.hespress.com/1323163-1323163.html)), sans adresse ni position publiées (la [page de la commune](https://www.ksarelkebir.ma/numero-utiles) ne donne que le numéro 15). | Ajouté dans `donnees/casernes_complement.csv` au centre-ville de Ksar El Kébir (OSM `place=city`), marqué « position approchée » : à Larache, centre-ville et caserne sont à 316 m. À remplacer par la position exacte si le commandement provincial la communique. |

## Signature

Rapport relu et validé par : A ☐ · B ☐
