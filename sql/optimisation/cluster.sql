-- Optimisation, couche 2 · CLUSTER : ranger les lignes dans l'ordre de l'index GiST, puis remesurer R1 à R3 · It6 · B
-- Des voisins dans l'espace deviennent voisins sur le disque : moins de blocs lus par requête spatiale.
-- Effet faible sur de petites tables : il grandit avec le volume (à noter tel quel dans docs/mesures.md).
SELECT set_config('feuxsig.machine', :'machine', false) AS machine \gset

-- Chaque partition de feu sur son propre index GiST (nom attribué par PostgreSQL : feu_AAAA_geom_idx)
DO $$
DECLARE p record;
BEGIN
  FOR p IN
    SELECT c.relname AS partition, i.relname AS index
    FROM pg_inherits h
    JOIN pg_class c ON c.oid = h.inhrelid
    JOIN pg_index x ON x.indrelid = c.oid
    JOIN pg_class i ON i.oid = x.indexrelid
    JOIN pg_am a ON a.oid = i.relam AND a.amname = 'gist'
    WHERE h.inhparent = 'feuxsig.feu'::regclass
  LOOP
    EXECUTE format('CLUSTER feuxsig.%I USING %I', p.partition, p.index);
  END LOOP;
END $$;
CLUSTER feuxsig.douar USING douar_geom_gist;
CLUSTER feuxsig.foret USING foret_geom_gist;
ANALYZE feuxsig.feu, feuxsig.douar, feuxsig.foret;

SELECT code, etat, temps_ms, blocs_lus, index_utilises FROM analyses.mesurer_reperes('après CLUSTER');
