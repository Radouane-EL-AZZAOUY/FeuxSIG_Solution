-- Mesures · R1 à R3 sans puis avec index GiST · It2 · A
-- Rejouable : les index sont supprimés, les requêtes mesurées, puis les index recréés et les requêtes remesurées.
-- Résultats : analyses.mesure (tableau dans docs/mesures.md : scripts/rapporter.sh mesures).
SELECT set_config('feuxsig.machine', :'machine', false) AS machine \gset

DROP INDEX IF EXISTS feuxsig.province_geom_gist, feuxsig.commune_geom_gist, feuxsig.douar_geom_gist,
  feuxsig.foret_geom_gist, feuxsig.route_geom_gist, feuxsig.caserne_geom_gist,
  feuxsig.plan_eau_geom_gist, feuxsig.feu_geom_gist;
ANALYZE feuxsig.douar, feuxsig.foret, feuxsig.caserne, feuxsig.feu;

SELECT code, etat, temps_ms, blocs_lus, noeuds FROM analyses.mesurer_reperes('sans index');

\ir index_gist.sql

SELECT code, etat, temps_ms, blocs_lus, noeuds, index_utilises FROM analyses.mesurer_reperes('avec index');
