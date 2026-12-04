# Validation de la carte de risque

La carte est recalculée sans les feux de 2022, puis confrontée à ces feux qu'elle n'a jamais vus (`sql/raster/validation.sql`). On ne retient que les détections à moins de 1 km d'une forêt, pour écarter les brûlages agricoles. WorldCover 2021 est antérieur aux feux de 2022 : la végétation d'après incendie ne fausse pas le test.

Lecture du gain : si 30 % de la surface est en classe 3 ou 4 mais que 70 % des feux de 2022 y tombent, la carte concentre bien le risque (gain = 70 / 30 ≈ 2,3). Un gain proche de 1 signifie que la carte ne fait pas mieux que le hasard.

## Résultats

<!-- auto:validation -->
| année testée | feux à moins de 1 km d'une forêt | feux en classe 3-4 (%) | surface en classe 3-4 (%) | gain | date |
| --- | --- | --- | --- | --- | --- |
| 2022 | 954 | 20.6 | 6.4 | 3.22 | 2026-12-03 |
<!-- /auto:validation -->

## Répartition de la carte finale (toutes les années)

<!-- auto:repartition -->
| classe | niveau | pixels | km2 | part (%) |
| --- | --- | --- | --- | --- |
| 1 | faible | 133402 | 1334 | 27.4 |
| 2 | moyen | 312812 | 3128 | 64.3 |
| 3 | élevé | 40477 | 405 | 8.3 |
| 4 | critique | 62 | 1 | 0.0 |
<!-- /auto:repartition -->

## Limites

- FIRMS détecte des points chauds de 375 m, pas des surfaces brûlées : la récurrence H mesure une fréquence de détection.
- La pondération (0,3 P + 0,4 V + 0,3 H) est fixée a priori ; une autre pondération peut se comparer avec la même requête.
- Une seule année de test : le gain varie d'une saison à l'autre.
