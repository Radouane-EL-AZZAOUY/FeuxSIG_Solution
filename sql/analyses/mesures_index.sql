-- Mesures · requêtes repères R1 à R4 sans puis avec index GiST · It2 · A
-- Rejouable : les index sont supprimés, les requêtes mesurées, puis les index recréés et les requêtes remesurées.
-- Les requêtes viennent de analyses.requete_repere (analyses/mesures.sql) : en ajouter une n'oblige pas à modifier ce script.
-- Résultats : analyses.mesure (tableau dans docs/mesures.md : scripts/rapporter.sh mesures).
SELECT set_config('feuxsig.machine', :'machine', false) AS machine \gset

-- Lignes remises dans l'ordre de chargement (clé primaire) : sur une base où CLUSTER (It6) les a déjà rangées dans
-- l'ordre spatial, « avec index » en profiterait et l'effet de CLUSTER disparaîtrait des mesures. Sans effet en It2.
SELECT t AS table_nom, analyses.ranger(t, 'insertion') AS tables_rangees
FROM unnest('{feuxsig.feu, feuxsig.douar, feuxsig.foret}'::regclass[]) t;

DROP INDEX IF EXISTS feuxsig.province_geom_gist, feuxsig.commune_geom_gist, feuxsig.douar_geom_gist,
  feuxsig.foret_geom_gist, feuxsig.route_geom_gist, feuxsig.caserne_geom_gist,
  feuxsig.plan_eau_geom_gist, feuxsig.feu_geom_gist;
ANALYZE feuxsig.douar, feuxsig.foret, feuxsig.caserne, feuxsig.feu;

SELECT code, etat, temps_ms, blocs_lus, noeuds FROM analyses.mesurer_reperes('sans index');

\ir index_gist.sql

SELECT code, etat, temps_ms, blocs_lus, noeuds, index_utilises FROM analyses.mesurer_reperes('avec index');
