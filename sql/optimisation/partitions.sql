-- Optimisation, couche 1 · élagage des partitions : l'été 2022 ne lit que feu_2022 · It6 · B
-- Comparaison avec une copie non partitionnée (mêmes lignes, mêmes index). Mesures : analyses.mesure (P1).
SELECT set_config('feuxsig.machine', :'machine', false) AS machine \gset

DROP TABLE IF EXISTS analyses.feu_plat;
-- Copie dans l'ordre de chargement : après CLUSTER (cluster.sql), feu est rangée dans l'ordre spatial et une copie
-- dans cet ordre disperserait l'été 2022 sur plus de blocs ; la mesure doit se rejouer à l'identique.
CREATE TABLE analyses.feu_plat AS SELECT * FROM feuxsig.feu ORDER BY id_feu;
CREATE INDEX feu_plat_geom_gist ON analyses.feu_plat USING GIST (geom);
CREATE INDEX feu_plat_date_idx ON analyses.feu_plat (date_acq);
ANALYZE analyses.feu_plat;

SELECT code, etat, temps_ms, blocs_lus, tables_lues
FROM analyses.mesurer('P1', 'partitionnée',
  $q$SELECT count(*) FROM feuxsig.feu WHERE date_acq BETWEEN '2022-06-01' AND '2022-09-30'$q$,
  analyses.volume('{feuxsig.feu}'))
UNION ALL
SELECT code, etat, temps_ms, blocs_lus, tables_lues
FROM analyses.mesurer('P1', 'non partitionnée',
  $q$SELECT count(*) FROM analyses.feu_plat WHERE date_acq BETWEEN '2022-06-01' AND '2022-09-30'$q$,
  analyses.volume('{analyses.feu_plat}'));
