-- F2 · Rapport qualité des géométries du modèle · It1 · A
-- Le rapport découvre lui-même les tables géométriques du schéma (geometry_columns) :
-- une table ajoutée au modèle y entre sans modifier ce script. Les partitions de feu sont
-- comptées à travers leur table mère.

CREATE OR REPLACE FUNCTION analyses.rapport_qualite(p_schema text DEFAULT 'feuxsig')
RETURNS TABLE (table_nom text, entites bigint, types text, srid text, invalides bigint, vides bigint)
LANGUAGE plpgsql STABLE AS $$
DECLARE
  t record;
BEGIN
  FOR t IN
    SELECT g.f_table_name AS nom, g.f_geometry_column AS colonne
    FROM geometry_columns g
    JOIN pg_class c ON c.relname = g.f_table_name
    JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = g.f_table_schema
    WHERE g.f_table_schema = p_schema AND c.relkind IN ('r', 'p') AND NOT c.relispartition
    ORDER BY g.f_table_name, g.f_geometry_column
  LOOP
    RETURN QUERY EXECUTE format(
      'SELECT %1$L::text, count(*),
              string_agg(DISTINCT GeometryType(%2$I), '', ''),
              string_agg(DISTINCT ST_SRID(%2$I)::text, '', ''),
              count(*) FILTER (WHERE NOT ST_IsValid(%2$I)),
              count(*) FILTER (WHERE ST_IsEmpty(%2$I))
       FROM %3$I.%1$I', t.nom, t.colonne, p_schema);
  END LOOP;
END $$;

DROP TABLE IF EXISTS analyses.qualite;
CREATE TABLE analyses.qualite AS
SELECT r.*, now() AS calcule_le FROM analyses.rapport_qualite() r;

SELECT table_nom, entites, types, srid, invalides, vides FROM analyses.qualite ORDER BY table_nom;
