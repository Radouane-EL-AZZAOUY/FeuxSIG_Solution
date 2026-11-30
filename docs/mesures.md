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
<!-- /auto:mesures -->


## Sedona contre PostGIS (It4)

La même jointure points × régions, sur la même archive, dans Sedona (trois stratégies) et dans PostGIS seul avec index GiST (S1). Régénéré par `scripts/rapporter.sh sedona`.

<!-- auto:sedona -->
<!-- /auto:sedona -->

Sur un seul ordinateur, Sedona n'est pas forcément plus rapide que PostGIS indexé : Spark paie un coût fixe de planification et de distribution. Ce qui compte est la mesure expliquée : à partir de quel volume le parallélisme compense ce coût, et pourquoi un cluster changerait la conclusion (les exécuteurs se partagent les partitions spatiales au lieu de se partager les cœurs d'une seule machine).

## Latence du temps réel (It5)

Temps entre la production d'un message par le producteur et l'alerte en base, sur le rejeu de juillet 2022 (`scripts/tester_flux.sh`). La phase avec interruption tue le consommateur au milieu du rejeu : mêmes feux et mêmes alertes attendus. La mise à disposition des détections par FIRMS (quelques heures après le passage du satellite) n'est pas comptée : l'objectif de 5 minutes porte sur notre chaîne.

<!-- auto:latence -->
<!-- /auto:latence -->
## Lecture

Sous quelques milliers de lignes, l'optimiseur peut garder un parcours séquentiel (`Seq Scan`) : c'est normal, lire toute une petite table coûte moins qu'un passage par l'index. L'effet de l'index se voit sur la plus grande table, `feu`.
