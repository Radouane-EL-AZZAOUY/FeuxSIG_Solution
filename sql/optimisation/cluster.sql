-- Optimisation, couche 2 · CLUSTER : ranger les lignes dans l'ordre de l'index GiST, puis remesurer R1 à R4 · It6 · B
-- Des voisins dans l'espace deviennent voisins sur le disque : moins de blocs lus par requête spatiale.
-- Effet faible sur de petites tables : il grandit avec le volume (à noter tel quel dans docs/mesures.md).
SELECT set_config('feuxsig.machine', :'machine', false) AS machine \gset

-- feu : chaque partition sur son propre index GiST (feu_AAAA_geom_idx) ; analyses.ranger est dans analyses/mesures.sql
SELECT t AS table_nom, analyses.ranger(t, 'spatial') AS tables_rangees
FROM unnest('{feuxsig.feu, feuxsig.douar, feuxsig.foret}'::regclass[]) t;
ANALYZE feuxsig.feu, feuxsig.douar, feuxsig.foret;

SELECT code, etat, temps_ms, blocs_lus, index_utilises FROM analyses.mesurer_reperes('après CLUSTER');
