# Scénario de démonstration (10 minutes)

À répéter une fois chronomètre en main avant la soutenance (critère « Démo » de It6). Tout est lancé avant l'arrivée du jury.

## Préparation (avant la démo)

```bash
docker compose --profile temps-reel --profile bigdata --profile web up -d
.venv/Scripts/python web/serveur.py                 # carte : http://localhost:8081 (.venv/bin/python hors Windows)
scripts/verifier.sh                                 # tous les contrôles au vert
```

Ouvrir à l'avance : la carte web, QGIS (`qgis/feuxsig.qgz`), l'interface Spark (http://localhost:4040 pendant un calcul) et un terminal dans le dépôt. Captures de secours dans `docs/rapport/` si Internet manque (fond OSM).

## Déroulé

| Temps | Étape | Ce qu'on montre | Commande ou geste |
| --- | --- | --- | --- |
| 1 min | Carte web | Zones à risque (4 classes), douars colorés par classe, clic sur un douar critique | navigateur, http://localhost:8081 |
| 2 min | F5 : douars prioritaires | Les 10 premiers et ce qui les place en tête : classe, distance à la caserne, population | requête ci-dessous |
| 2 min | Rejeu Kafka | Une détection arrive, l'alerte apparaît sur la carte (rafraîchie toutes les 30 s) et dans QGIS | `$PY kafka/producteur.py rejeu donnees/rejeu_demo.csv --acceleration 3600` |
| 2 min | Sedona | Trois stratégies de jointure, opérateur du plan, temps contre PostGIS | `docs/mesures.md`, interface Spark |
| 2 min | Index et partitions | Plan de R1 sans puis avec index ; élagage : seule `feu_2022` est lue | `docs/mesures.md`, requête ci-dessous |
| 1 min | Validation et limites | Gain sur 2022, ce que la carte ne sait pas faire | `docs/validation.md` |

```sql
-- Étape 2 : les 10 douars prioritaires
SELECT rang, nom, niveau, round(dist_caserne_m) AS caserne_m, population_500m
FROM analyses.douars_prioritaires ORDER BY rang LIMIT 10;

-- Étape 5 : élagage des partitions
EXPLAIN SELECT count(*) FROM feuxsig.feu WHERE date_acq BETWEEN '2022-06-01' AND '2022-09-30';
```

Le consommateur tourne dans un second terminal pendant toute la démo : `$PY kafka/consommateur.py`, avec `PY=.venv/Scripts/python` sous Windows (`.venv/bin/python` ailleurs). Pour le rejeu, préparer un petit fichier de quelques journées chargées :

```bash
scripts/exporter_rejeu.sh 2022-07-12 2022-07-14 donnees/rejeu_demo.csv
docker compose exec -T db psql -U feuxsig -d feuxsig -c "SELECT feuxsig.vider_periode('2022-07-12', '2022-07-14')"
```

## Répétition technique

`scripts/repeter_demo.sh` exécute chaque étape du déroulé sur la base, la chronomètre et vérifie son résultat (couches dessinées, alertes créées par le rejeu, élagage des partitions…). Elle garantit que tout fonctionne le jour J ; la répétition orale, chronomètre en main, reste à faire à deux.

<!-- auto:repetition -->
Répétition technique du 2026-12-03 (`scripts/repeter_demo.sh`), base feuxsig : 6 étape(s) sur 6 réussie(s), temps de parole prévu 10 min. Captures dans `donnees/demo/`.

| Étape | Ce qui est vérifié | Exécution | Temps de parole | Résultat |
| --- | --- | --- | --- | --- |
| 1 | Carte web : risque, douars, alertes | 16 s | 60 s | OK |
| 2 | F5 : les 10 douars prioritaires | 1 s | 120 s | OK |
| 3 | Rejeu Kafka : détection → alerte sur la carte | 58 s | 120 s | OK |
| 4 | Sedona contre PostGIS | 2 s | 120 s | OK |
| 5 | Index et élagage des partitions | 1 s | 120 s | OK |
| 6 | Validation sur 2022 | 1 s | 60 s | OK |
<!-- /auto:repetition -->

## Répétition orale

| Date | Durée totale | Incidents | Corrections |
| --- | --- | --- | --- |

## Questions probables

- Pourquoi 32629 ? UTM 29 N couvre le nord du Maroc : distances et surfaces en mètres, sans déformation notable sur la province (0,08 % au plus d'écart avec `geography`, voir `docs/mesures.md`).
- Pourquoi Sedona n'est-il pas plus rapide ? Une seule machine : la diffusion ne bat PostGIS indexé que d'un facteur 1,8, et le partitionnement spatial est plus lent que PostGIS, car le coût fixe de Spark (redistribution, sérialisation) n'est pas amorti sans cluster (voir `docs/mesures.md`).
- Que se passe-t-il si le consommateur tombe ? L'offset n'est validé qu'après la transaction ; au redémarrage il relit, et `ON CONFLICT` évite tout doublon (essai : `scripts/tester_flux.sh`).
