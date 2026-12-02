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
| P1 | non partitionnée | 0.2 | 57 | feu_plat_date_idx | analyses.feu_plat 3456 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| P1 | partitionnée | 0.2 | 17 | — | feuxsig.feu 3456 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| R1 | sans index | 976.5 | 587732 | — | feuxsig.feu 3456 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| R1 | avec index | 52.2 | 11600 | foret_geom_gist | feuxsig.feu 3456 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| R1 | après CLUSTER | 26.7 | 11247 | foret_geom_gist | feuxsig.feu 3456 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| R2 | sans index | 786.3 | 72450 | — | feuxsig.douar 1075 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| R2 | avec index | 11.0 | 4098 | foret_geom_gist | feuxsig.douar 1075 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| R2 | après CLUSTER | 10.8 | 4098 | foret_geom_gist | feuxsig.douar 1075 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| R3 | sans index | 2.6 | 1090 | — | feuxsig.douar 1075 · feuxsig.caserne 1 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| R3 | avec index | 2.9 | 1090 | — | feuxsig.douar 1075 · feuxsig.caserne 1 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| R3 | après CLUSTER | 2.9 | 1090 | — | feuxsig.douar 1075 · feuxsig.caserne 1 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |
| S1 | PostGIS indexé | 43663.1 | 16788455 | regions_med_geom_gist | brut.firms_med 4464481 · brut.regions_med 879 | AMD Ryzen 5 5600U, 23 Go | 2026-11-30 |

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
| diffusion | 5.2 | 4438889 | BroadcastIndexJoin | 4464481 | 64 |
| kdbtree | 101.04 | 4438889 | RangeJoin | 4464481 | 64 |
| quadtree | 101.36 | 4438889 | RangeJoin | 4464481 | 64 |

| moteur | temps (s, 2e exécution) | volume | machine |
| --- | --- | --- | --- |
| PostGIS indexé | 43.66 | brut.firms_med 4464481 · brut.regions_med 879 | AMD Ryzen 5 5600U, 23 Go |
<!-- /auto:sedona -->

Sur un seul ordinateur, Sedona n'est pas forcément plus rapide que PostGIS indexé : Spark paie un coût fixe de planification et de distribution. Ce qui compte est la mesure expliquée : à partir de quel volume le parallélisme compense ce coût, et pourquoi un cluster changerait la conclusion (les exécuteurs se partagent les partitions spatiales au lieu de se partager les cœurs d'une seule machine).

## Latence du temps réel (It5)

Temps entre la production d'un message par le producteur et l'alerte en base, sur le rejeu de juillet 2022 (`scripts/tester_flux.sh`). La phase avec interruption tue le consommateur au milieu du rejeu : mêmes feux et mêmes alertes attendus. La mise à disposition des détections par FIRMS (quelques heures après le passage du satellite) n'est pas comptée : l'objectif de 5 minutes porte sur notre chaîne.

<!-- auto:latence -->
| rejeu de juillet 2022 | feux | alertes | médiane (min:s) | 95e centile (min:s) | date |
| --- | --- | --- | --- | --- | --- |
| sans interruption | 870 | 2611 | 00:00.961 | 00:01.470 | 2026-11-30 |
| avec interruption | 870 | 2611 | 00:01.251 | 00:02.557 | 2026-11-30 |
<!-- /auto:latence -->
## Lecture

Sous quelques milliers de lignes, l'optimiseur peut garder un parcours séquentiel (`Seq Scan`) : c'est normal, lire toute une petite table coûte moins qu'un passage par l'index. L'effet de l'index se voit sur la plus grande table, `feu`.
