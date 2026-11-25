# Mesures de performance

Chaque temps est la seconde de deux exécutions, prise dans `EXPLAIN (ANALYZE, BUFFERS)` ; la fonction `analyses.mesurer` enregistre chaque mesure dans `analyses.mesure` avec sa date, le volume concerné et la machine (`MACHINE` dans `.env`). Les tableaux sont régénérés par `scripts/rapporter.sh mesures`.

## Machines

| Poste | Processeur, mémoire | Docker (mémoire allouée) |
| --- | --- | --- |
| Poste 1 | AMD Ryzen 5 5600U (6 cœurs, 12 fils), 23 Go | 11,3 Go, 12 processeurs |
| Poste 2 | | |
