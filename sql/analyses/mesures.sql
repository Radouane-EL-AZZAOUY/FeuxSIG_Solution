-- Mesures · outillage commun des mesures de performance (It2, It4, It6) · It2 · A
-- Une seule façon de mesurer : deux exécutions EXPLAIN (ANALYZE, BUFFERS), la seconde retenue,
-- enregistrées dans analyses.mesure avec la date, le volume et la machine.
-- Rejouable : l'historique des mesures est conservé ; fonctions et requêtes repères sont remplacées.

CREATE TABLE IF NOT EXISTS analyses.mesure (
  id_mesure      SERIAL PRIMARY KEY,
  code           TEXT NOT NULL,             -- R1 à R4, P1, S1
  etat           TEXT NOT NULL,             -- sans index, avec index, après CLUSTER…
  temps_ms       NUMERIC NOT NULL,          -- seconde exécution
  temps_1_ms     NUMERIC,                   -- première exécution (cache froid)
  blocs_lus      BIGINT,                    -- shared hit + read du nœud racine
  blocs_disque   BIGINT,                    -- shared read
  noeuds         TEXT,                      -- types de nœuds présents dans le plan
  index_utilises TEXT,
  tables_lues    TEXT,                      -- relations parcourues (élagage des partitions en It6)
  volume         TEXT,                      -- lignes des tables concernées
  machine        TEXT,
  mesure_le      TIMESTAMPTZ NOT NULL DEFAULT now(),
  plan           JSONB);

-- Temps de planification (choix du plan par l'optimiseur), distinct du temps d'exécution du plan choisi.
-- Ajouté après coup : les bases déjà construites reçoivent la colonne, les anciennes mesures la laissent vide.
ALTER TABLE analyses.mesure ADD COLUMN IF NOT EXISTS planification_ms NUMERIC;   -- seconde exécution

-- Nombre de lignes de chaque table, en clair : « feuxsig.feu 41 230 · feuxsig.foret 1 204 »
CREATE OR REPLACE FUNCTION analyses.volume(p_tables text[])
RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE t text; n bigint; morceaux text[] := '{}';
BEGIN
  FOREACH t IN ARRAY p_tables LOOP
    EXECUTE format('SELECT count(*) FROM %s', t::regclass) INTO n;
    morceaux := morceaux || format('%s %s', t, n);
  END LOOP;
  RETURN array_to_string(morceaux, ' · ');
END $$;

-- Range physiquement les lignes d'une table dans l'ordre d'un de ses index : 'spatial' (index GiST, CLUSTER de It6)
-- ou 'insertion' (clé primaire, ordre de chargement). Une table partitionnée est rangée partition par partition :
-- CLUSTER sur la table partitionnée elle-même est refusé dans une transaction. Renvoie le nombre de tables rangées.
CREATE OR REPLACE FUNCTION analyses.ranger(p_table regclass, p_ordre text)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE f record; n integer := 0;
BEGIN
  IF p_ordre NOT IN ('spatial', 'insertion') THEN
    RAISE EXCEPTION 'ordre inconnu : % (attendu : spatial ou insertion)', p_ordre;
  END IF;
  FOR f IN
    SELECT t.relid::regclass AS feuille, i.relname AS index
    FROM (SELECT relid FROM pg_partition_tree(p_table) WHERE isleaf          -- partitions d'une table partitionnée
          UNION SELECT oid FROM pg_class WHERE oid = p_table AND relkind = 'r') t   -- ou la table elle-même
    JOIN pg_index x ON x.indrelid = t.relid
    JOIN pg_class i ON i.oid = x.indexrelid
    JOIN pg_am a ON a.oid = i.relam
    WHERE CASE p_ordre WHEN 'spatial' THEN a.amname = 'gist' ELSE x.indisprimary END
  LOOP
    EXECUTE format('CLUSTER %s USING %I', f.feuille, f.index);
    n := n + 1;
  END LOOP;
  RETURN n;
END $$;

-- Mesure d'une requête : deux exécutions, la seconde retenue
CREATE OR REPLACE FUNCTION analyses.mesurer(p_code text, p_etat text, p_requete text, p_volume text DEFAULT NULL)
RETURNS analyses.mesure LANGUAGE plpgsql AS $$
DECLARE
  premier json;
  second  jsonb;
  m analyses.mesure;
BEGIN
  EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ' || p_requete INTO premier;
  EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ' || p_requete INTO second;
  INSERT INTO analyses.mesure (code, etat, temps_ms, temps_1_ms, planification_ms, blocs_lus, blocs_disque,
                              noeuds, index_utilises, tables_lues, volume, machine, plan)
  VALUES (p_code, p_etat,
          round((second -> 0 ->> 'Execution Time')::numeric, 1),
          round((premier::jsonb -> 0 ->> 'Execution Time')::numeric, 1),
          round((second -> 0 ->> 'Planning Time')::numeric, 2),
          (second -> 0 -> 'Plan' ->> 'Shared Hit Blocks')::bigint
            + (second -> 0 -> 'Plan' ->> 'Shared Read Blocks')::bigint,
          (second -> 0 -> 'Plan' ->> 'Shared Read Blocks')::bigint,
          (SELECT string_agg(DISTINCT x #>> '{}', ', ') FROM jsonb_path_query(second, 'strict $.**."Node Type"') x),
          (SELECT string_agg(DISTINCT x #>> '{}', ', ') FROM jsonb_path_query(second, 'strict $.**."Index Name"') x),
          (SELECT string_agg(DISTINCT x #>> '{}', ', ') FROM jsonb_path_query(second, 'strict $.**."Relation Name"') x),
          p_volume, current_setting('feuxsig.machine', true), second)
  RETURNING * INTO m;
  RETURN m;
END $$;

-- Requêtes repères, écrites une seule fois et remesurées à chaque optimisation (It2, puis CLUSTER en It6)
CREATE TABLE IF NOT EXISTS analyses.requete_repere (
  code    TEXT PRIMARY KEY,
  libelle TEXT NOT NULL,
  tables  TEXT[] NOT NULL,
  requete TEXT NOT NULL);

INSERT INTO analyses.requete_repere (code, libelle, tables, requete) VALUES
('R1', 'feux par forêt (filtre topologique ST_Within)', '{feuxsig.feu, feuxsig.foret}', $q$
  SELECT fo.id_foret, count(*) AS nb_feux
  FROM feuxsig.feu f JOIN feuxsig.foret fo ON ST_Within(f.geom, fo.geom)
  GROUP BY fo.id_foret $q$),
('R2', 'douars à moins de 1 km d''une forêt (ST_DWithin)', '{feuxsig.douar, feuxsig.foret}', $q$
  SELECT d.id_douar FROM feuxsig.douar d
  WHERE EXISTS (SELECT 1 FROM feuxsig.foret fo WHERE ST_DWithin(d.geom, fo.geom, 1000)) $q$),
('R3', 'caserne la plus proche de chaque douar (KNN <->)', '{feuxsig.douar, feuxsig.caserne}', $q$
  SELECT d.id_douar, c.id_caserne, ST_Distance(d.geom, c.geom) AS dist_m
  FROM feuxsig.douar d
  CROSS JOIN LATERAL (SELECT id_caserne, geom FROM feuxsig.caserne
                      ORDER BY geom <-> d.geom LIMIT 1) c $q$),
-- R4 : même recherche KNN que R3, mais sur une table assez grande pour que l'index serve.
-- caserne n'a que quelques lignes (R3 reste en Seq Scan) ; douar en a un millier.
('R4', 'douar le plus proche de chaque détection (KNN <->)', '{feuxsig.feu, feuxsig.douar}', $q$
  SELECT f.id_feu, d.id_douar, ST_Distance(f.geom, d.geom) AS dist_m
  FROM feuxsig.feu f
  CROSS JOIN LATERAL (SELECT id_douar, geom FROM feuxsig.douar
                      ORDER BY geom <-> f.geom LIMIT 1) d $q$)
ON CONFLICT (code) DO UPDATE SET libelle = EXCLUDED.libelle, tables = EXCLUDED.tables, requete = EXCLUDED.requete;

CREATE OR REPLACE FUNCTION analyses.mesurer_reperes(p_etat text)
RETURNS SETOF analyses.mesure LANGUAGE plpgsql AS $$
DECLARE r analyses.requete_repere;
BEGIN
  FOR r IN SELECT * FROM analyses.requete_repere ORDER BY code LOOP
    RETURN NEXT analyses.mesurer(r.code, p_etat, r.requete, analyses.volume(r.tables));
  END LOOP;
END $$;

-- Dernière mesure de chaque requête dans chaque état
CREATE OR REPLACE VIEW analyses.mesure_derniere AS
SELECT DISTINCT ON (code, etat) *
FROM analyses.mesure
ORDER BY code, etat, mesure_le DESC;
