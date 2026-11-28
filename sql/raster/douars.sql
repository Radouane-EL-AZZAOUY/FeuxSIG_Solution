-- F5 complète · classe de risque, population à moins de 500 m et rang de priorité des douars · It3 · A
-- Complète analyses.douar_exposition (It2) ; la vue des priorités reste à jour d'elle-même.

ALTER TABLE analyses.douar_exposition
  ADD COLUMN IF NOT EXISTS classe_risque   INT,
  ADD COLUMN IF NOT EXISTS population_500m INT;

CREATE OR REPLACE FUNCTION analyses.classer_douars()
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE n bigint;
BEGIN
  UPDATE analyses.douar_exposition e SET
    classe_risque   = ST_Value(r.rast, d.geom),
    population_500m = round((ST_SummaryStats(ST_Clip(p.rast, ST_Buffer(d.geom, 500)))).sum)
  FROM feuxsig.douar d, analyses.risque r, analyses.population p
  WHERE d.id_douar = e.id_douar;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;

SELECT analyses.classer_douars() AS douars_classes;

-- Douars à moins de 1 km d'une forêt, du plus prioritaire au moins prioritaire :
-- classe de risque, puis éloignement des secours, puis population exposée
CREATE OR REPLACE VIEW analyses.douars_prioritaires AS
SELECT d.geom, e.*,
       (ARRAY['faible', 'moyen', 'élevé', 'critique'])[e.classe_risque] AS niveau,
       rank() OVER (ORDER BY e.classe_risque DESC NULLS LAST, e.dist_caserne_m DESC,
                             e.population_500m DESC NULLS LAST) AS rang
FROM analyses.douar_exposition e JOIN feuxsig.douar d USING (id_douar)
WHERE e.dist_foret_m <= 1000;

-- La vue cartographique de It2 reprend les deux colonnes ajoutées ici (classe, population)
CREATE OR REPLACE VIEW analyses.douars_carte AS
SELECT d.geom, e.* FROM analyses.douar_exposition e JOIN feuxsig.douar d USING (id_douar);

SELECT rang, nom, niveau, round(dist_caserne_m) AS dist_caserne_m, population_500m
FROM analyses.douars_prioritaires ORDER BY rang LIMIT 10;
