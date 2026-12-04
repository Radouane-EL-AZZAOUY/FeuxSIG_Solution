# Mesures de performance

Chaque temps est la seconde de deux exécutions, prise dans `EXPLAIN (ANALYZE, BUFFERS)` ; la fonction `analyses.mesurer` enregistre chaque mesure dans `analyses.mesure` avec sa date, le volume concerné et la machine (`MACHINE` dans `.env`). Les tableaux sont régénérés par `scripts/rapporter.sh mesures`.

## Machines

| Poste | Processeur, mémoire | Docker (mémoire allouée) |
| --- | --- | --- |
| Poste 1 | AMD Ryzen 5 5600U (6 cœurs, 12 fils), 23 Go | 11,3 Go, 12 processeurs |
| Poste 2 | | |

## Requêtes repères et optimisations

R1 à R3 sont mesurées sans index puis avec index GiST en It2 (`scripts/executer_sql.sh analyses/r1_r3_mesures.sql`), puis après `CLUSTER` en It6 ; P1 compare la table partitionnée à une copie non partitionnée (It6) ; S1 est la jointure du bassin méditerranéen dans PostGIS seul (It4).

<!-- auto:mesures -->
| requete | etat | temps (ms, 2e exécution) | blocs lus | index | volume | machine | date |
| --- | --- | --- | --- | --- | --- | --- | --- |
| P1 | non partitionnée | 0.2 | 38 | feu_plat_date_idx | analyses.feu_plat 3456 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| P1 | partitionnée | 0.2 | 18 | — | feuxsig.feu 3456 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| R1 | sans index | 809.5 | 587741 | — | feuxsig.feu 3456 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| R1 | avec index | 52.6 | 11385 | foret_geom_gist | feuxsig.feu 3456 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| R1 | après CLUSTER | 27.9 | 11244 | foret_geom_gist | feuxsig.feu 3456 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| R2 | sans index | 1013.0 | 72450 | — | feuxsig.douar 1075 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| R2 | avec index | 11.9 | 4098 | foret_geom_gist | feuxsig.douar 1075 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| R2 | après CLUSTER | 10.8 | 4098 | foret_geom_gist | feuxsig.douar 1075 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| R3 | sans index | 3.2 | 1090 | — | feuxsig.douar 1075 · feuxsig.caserne 2 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| R3 | avec index | 3.4 | 1090 | — | feuxsig.douar 1075 · feuxsig.caserne 2 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| R3 | après CLUSTER | 3.5 | 1090 | — | feuxsig.douar 1075 · feuxsig.caserne 2 | AMD Ryzen 5 5600U, 23 Go | 2026-12-03 |
| S1 | PostGIS indexé | 62840.3 | 26096898 | regions_med_geom_gist | brut.firms_med 6892056 · brut.regions_med 879 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |

| requete | libelle |
| --- | --- |
| R1 | feux par forêt (filtre topologique ST_Within) |
| R2 | douars à moins de 1 km d'une forêt (ST_DWithin) |
| R3 | caserne la plus proche de chaque douar (KNN <->) |
<!-- /auto:mesures -->


## Sedona contre PostGIS (It4)

La même jointure points × régions, sur la même archive, dans Sedona (trois stratégies) et dans PostGIS seul avec index GiST (S1). Régénéré par `scripts/rapporter.sh sedona`.

<!-- auto:sedona -->
| stratégie Sedona | temps (s, 2e exécution) | détections jointes | opérateur du plan | volume | partitions |
| --- | --- | --- | --- | --- | --- |
| diffusion | 10.86 | 6851127 | BroadcastIndexJoin | 6892056 | 64 |
| quadtree | 127.3 | 6851127 | RangeJoin | 6892056 | 64 |
| kdbtree | 159.94 | 6851127 | RangeJoin | 6892056 | 64 |

| moteur | temps (s, 2e exécution) | volume | machine |
| --- | --- | --- | --- |
| PostGIS indexé | 62.84 | brut.firms_med 6892056 · brut.regions_med 879 | AMD Ryzen 5 5600U, 23 Go |
<!-- /auto:sedona -->

Lecture des mesures sur l'archive réelle (6,9 millions de détections, 879 régions, un poste à 12 fils) :

- **Diffusion des régions** : la plus rapide, et de loin. Les 879 polygones tiennent en mémoire ; chaque tâche les reçoit avec leur index et parcourt sa part des points sans aucun échange entre tâches. Sedona y bat PostGIS indexé d'un facteur 5,8, parce que Spark occupe les 12 fils là où la jointure PostGIS n'utilise que quelques processus parallèles.
- **KDB-Tree et Quad-Tree** : 12 à 15 fois plus lents que la diffusion. Le partitionnement spatial redistribue les 6,9 millions de points entre partitions (shuffle) puis duplique les régions qui chevauchent plusieurs cellules ; sur un seul poste, ce coût n'achète rien. Il devient rentable quand les polygones sont trop nombreux ou trop lourds pour être diffusés, ou sur un cluster où chaque exécuteur garde ses partitions en mémoire.
- **Conclusion** : la bonne stratégie dépend du côté le plus petit de la jointure ; l'optimiseur de Sedona choisit seul la diffusion sous son seuil (`sedona.join.autoBroadcastJoinThreshold`), que le notebook désactive pour comparer.

## Latence du temps réel (It5)

Temps entre la production d'un message par le producteur et l'alerte en base, sur le rejeu de juillet 2022 (`scripts/tester_flux.sh`). La phase avec interruption tue le consommateur au milieu du rejeu : mêmes feux et mêmes alertes attendus. La mise à disposition des détections par FIRMS (quelques heures après le passage du satellite) n'est pas comptée : l'objectif de 5 minutes porte sur notre chaîne.

<!-- auto:latence -->
| rejeu de juillet 2022 | feux | alertes | médiane (min:s) | 95e centile (min:s) | date |
| --- | --- | --- | --- | --- | --- |
| sans interruption | 870 | 2611 | 00:00.870 | 00:01.400 | 2026-12-03 |
| avec interruption | 870 | 2611 | 00:01.210 | 00:02.327 | 2026-12-03 |
<!-- /auto:latence -->
## Lecture

Sous quelques milliers de lignes, l'optimiseur peut garder un parcours séquentiel (`Seq Scan`) : c'est normal, lire toute une petite table coûte moins qu'un passage par l'index. L'effet de l'index se voit sur la plus grande table, `feu`.
