# Mesures de performance

Chaque temps est la seconde de deux exécutions, prise dans `EXPLAIN (ANALYZE, BUFFERS)` ; la fonction `analyses.mesurer` enregistre chaque mesure dans `analyses.mesure` avec sa date, le volume concerné et la machine (`MACHINE` dans `.env`). Les tableaux sont régénérés par `scripts/rapporter.sh mesures`.

## Machines

| Poste | Processeur, mémoire | Docker (mémoire allouée) |
| --- | --- | --- |
| Poste 1 | AMD Ryzen 5 5600U (6 cœurs, 12 fils), 23 Go | 11,3 Go, 12 processeurs |
| Poste 2 | | |

## Requêtes repères et optimisations

R1 à R4 sont mesurées sans index puis avec index GiST en It2 (`scripts/executer_sql.sh analyses/mesures_index.sql`), puis après `CLUSTER` en It6 ; P1 compare la table partitionnée à une copie non partitionnée (It6) ; S1 est la jointure du bassin méditerranéen dans PostGIS seul (It4). Les deux temps viennent de la seconde exécution : la planification est le temps que l'optimiseur met à choisir le plan, l'exécution celui du plan choisi.

Avant de mesurer, `mesures_index.sql` remet `feu`, `douar` et `foret` dans l'ordre de chargement (`analyses.ranger`, sur la clé primaire). Sans cela, rejouer les mesures après It6 profiterait du rangement spatial de `CLUSTER`, dont l'effet disparaîtrait du tableau.

<!-- auto:mesures -->
| requete | etat | exécution (ms) | planification (ms) | blocs lus | index | volume | machine | date |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P1 | non partitionnée | 0.3 | 0.07 | 23 | feu_plat_date_idx | analyses.feu_plat 3456 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| P1 | partitionnée | 0.3 | 0.11 | 17 | — | feuxsig.feu 3456 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R1 | sans index | 1344.4 | 1.47 | 622300 | — | feuxsig.feu 3456 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R1 | avec index | 81.9 | 1.32 | 11544 | foret_geom_gist | feuxsig.feu 3456 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R1 | après CLUSTER | 26.5 | 1.11 | 11257 | foret_geom_gist | feuxsig.feu 3456 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R2 | sans index | 1235.7 | 2.27 | 71124 | — | feuxsig.douar 1075 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R2 | avec index | 11.1 | 1.54 | 4084 | foret_geom_gist | feuxsig.douar 1075 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R2 | après CLUSTER | 11.9 | 1.46 | 4098 | foret_geom_gist | feuxsig.douar 1075 · feuxsig.foret 416 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R3 | sans index | 4.8 | 0.06 | 1090 | — | feuxsig.douar 1075 · feuxsig.caserne 2 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R3 | avec index | 5.0 | 0.05 | 1090 | — | feuxsig.douar 1075 · feuxsig.caserne 2 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R3 | après CLUSTER | 3.5 | 0.05 | 1090 | — | feuxsig.douar 1075 · feuxsig.caserne 2 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R4 | sans index | 1769.1 | 0.31 | 51900 | — | feuxsig.feu 3456 · feuxsig.douar 1075 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R4 | avec index | 74.3 | 0.46 | 13534 | douar_geom_gist | feuxsig.feu 3456 · feuxsig.douar 1075 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| R4 | après CLUSTER | 73.5 | 0.29 | 11545 | douar_geom_gist | feuxsig.feu 3456 · feuxsig.douar 1075 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |
| S1 | PostGIS indexé | 19663.3 | 1.10 | 11366995 | firms_med_geom_gist | brut.firms_med 6892056 · brut.regions_med 879 | AMD Ryzen 5 5600U, 23 Go | 2026-12-07 |

| requete | libelle |
| --- | --- |
| R1 | feux par forêt (filtre topologique ST_Within) |
| R2 | douars à moins de 1 km d'une forêt (ST_DWithin) |
| R3 | caserne la plus proche de chaque douar (KNN <->) |
| R4 | douar le plus proche de chaque détection (KNN <->) |
<!-- /auto:mesures -->

### Lecture : rectangles englobants, filtre puis raffinement

Dans PostGIS, l'index GiST d'une colonne `geometry` est un **R-tree**. Chaque géométrie y est remplacée par son rectangle englobant (MBR, le rectangle que renvoie `ST_Envelope`), et chaque nœud de l'arbre porte le rectangle qui contient ceux de ses enfants. Un index B-tree ne convient pas ici : il range des valeurs sur un seul axe, et deux points proches en x peuvent être loin en y. Le projet n'en a qu'un, sur la date de la copie non partitionnée (`feu_plat_date_idx`, P1), une clé qui a bien un ordre linéaire.

Les plans enregistrés dans `analyses.mesure` montrent les deux temps de chaque requête spatiale :

| Requête | 1. Filtre par l'index, sur les rectangles (`Index Cond`) | 2. Raffinement, sur la géométrie exacte (`Filter`) |
| --- | --- | --- |
| R1 · `ST_Within` | `geom ~ f.geom` : le rectangle de la forêt contient celui du feu | `st_within` : matrice DE-9IM calculée par GEOS |
| R2 · `ST_DWithin` 1 km | `geom && st_expand(d.geom, 1000)` : chevauchement avec le rectangle du douar agrandi de 1 km | `st_dwithin` : distance exacte, au plus 1 000 m |
| R4 · KNN `<->` | `Order By: geom <-> f.geom` : l'arbre est parcouru du rectangle le plus proche au plus lointain | aucun : `LIMIT 1` arrête le parcours au premier douar |

Sans index, chaque paire est testée sur la géométrie exacte. Le coût croît comme le produit des deux tables : R4 calcule 3 456 × 1 075 distances, puis trie. Avec l'index, le filtre écarte presque toutes les paires sur de simples comparaisons de rectangles. R1 passe ainsi de 1 344 à 82 ms, R2 de 1 236 à 11 ms et R4 de 1 769 à 74 ms.

- **R3 contre R4.** La même recherche KNN donne deux résultats différents. Avec 2 casernes, lire toute la table coûte moins qu'un passage par l'index : l'optimiseur garde un parcours séquentiel (`Seq Scan`), et il a raison. Avec 1 075 douars, il prend `douar_geom_gist`. Le projet ne met jamais `<->` dans un `WHERE` : pour un rayon connu, `ST_DWithin` (R2) ; pour « le plus proche » sans rayon, `ORDER BY <-> LIMIT k` (R3, R4).
- **Construction et vie de l'index.** Les index sont créés une fois, sur les données déjà chargées (`analyses/index_gist.sql`, It2). Ils sont ensuite tenus à jour ligne par ligne : chaque détection reçue par Kafka (It5) descend dans l'arbre vers la feuille dont le rectangle s'agrandit le moins, et un nœud plein est coupé en deux.
- **`CLUSTER`** range les lignes sur le disque dans l'ordre de l'index : des voisins dans l'espace se retrouvent dans les mêmes blocs. R4 lit 13 534 blocs avant et 11 545 après (−15 %) ; R1 passe de 82 à 27 ms. Sur des tables de cette taille, l'effet reste modeste : il grandit avec le volume.

### Pourquoi `geometry` en 32629 plutôt que `geography`

Toutes les géométries du modèle sont de type `geometry` dans le système projeté UTM 29 N (EPSG:32629, en mètres). Les calculs se font dans le plan, sans passer par l'ellipsoïde comme avec `geography`, ce qui coûte moins cher. Il reste à vérifier que la projection ne déforme pas trop les distances. La zone d'étude s'étend de 6,35° à 5,35° de longitude ouest : elle déborde un peu du fuseau 29 (12° à 6° O), où la déformation est la plus forte. Le contrôle It2 compare la distance de chaque douar à sa caserne en `geometry` 32629 et en `geography`. L'écart est de 0,060 % en moyenne et de 0,077 % au plus, soit 48 m sur 66 km et environ 1,5 m sur le rayon d'alerte de 2 km. `geography` n'apporterait donc rien d'utile ici. Elle deviendrait nécessaire pour mesurer des distances à l'échelle du bassin méditerranéen ; la jointure de It4 (S1 et Sedona) n'en a pas besoin et reste en degrés (4326), car `ST_Contains` est une relation topologique, indépendante de l'unité.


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
| PostGIS indexé | 19.66 | brut.firms_med 6892056 · brut.regions_med 879 | AMD Ryzen 5 5600U, 23 Go |
<!-- /auto:sedona -->

Lecture des mesures sur l'archive réelle (6,9 millions de détections, 879 régions, un poste à 12 fils) :

- **Diffusion des régions** : la plus rapide, et de loin. Les 879 polygones tiennent en mémoire ; chaque tâche les reçoit avec leur index et parcourt sa part des points sans aucun échange entre tâches. Sedona y bat PostGIS indexé d'un facteur 1,8 (10,9 s contre 19,7 s) : Spark répartit les points sur les 12 fils, alors que PostGIS exécute la jointure dans un seul processus, une recherche dans l'index des points pour chacune des 879 régions.
- **KDB-Tree et Quad-Tree** : 12 à 15 fois plus lents que la diffusion, et plus lents que PostGIS seul. Le partitionnement spatial redistribue les 6,9 millions de points entre partitions (shuffle) puis duplique les régions qui chevauchent plusieurs cellules ; sur un seul poste, ce coût n'achète rien. Il devient rentable quand les polygones sont trop nombreux ou trop lourds pour être diffusés, ou sur un cluster où chaque exécuteur garde ses partitions en mémoire.
- **Conclusion** : la bonne stratégie dépend du côté le plus petit de la jointure ; l'optimiseur de Sedona choisit seul la diffusion sous son seuil (`sedona.join.autoBroadcastJoinThreshold`), que le notebook désactive pour comparer.
- **Correctif de S1** : la première mesure (62,8 s) passait sans l'index des points. La chaîne remplissait la géométrie par un `UPDATE` des 6,9 millions de lignes, puis créait l'index dans la même transaction : PostgreSQL marque alors l'index `indcheckxmin` et l'ignore jusqu'à la fin de la transaction. L'optimiseur parcourait donc tous les points et cherchait la région de chacun dans l'index des régions, 6,9 millions de recherches, au lieu de 879. La géométrie est maintenant calculée à l'import (colonne générée), la table est nettoyée (`VACUUM ANALYZE`, 848 Mo au lieu de 1 478 Mo), et un contrôle It4 vérifie que S1 passe par `firms_med_geom_gist`. Même requête, même résultat, trois fois moins de temps : seul le plan a changé.

## Latence du temps réel (It5)

Temps entre la production d'un message par le producteur et l'alerte en base, sur le rejeu de juillet 2022 (`scripts/tester_flux.sh`). La phase avec interruption tue le consommateur au milieu du rejeu : mêmes feux et mêmes alertes attendus. La mise à disposition des détections par FIRMS (quelques heures après le passage du satellite) n'est pas comptée : l'objectif de 5 minutes porte sur notre chaîne.

<!-- auto:latence -->
| rejeu de juillet 2022 | feux | alertes | médiane (min:s) | 95e centile (min:s) | date |
| --- | --- | --- | --- | --- | --- |
| sans interruption | 870 | 2611 | 00:00.870 | 00:01.400 | 2026-12-03 |
| avec interruption | 870 | 2611 | 00:01.210 | 00:02.327 | 2026-12-03 |
<!-- /auto:latence -->
