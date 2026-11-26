-- Index GiST de toutes les géométries du modèle · It2 · A
-- Créés en It2 seulement (mesures avant / après), puis toujours présents. Nom : <table>_geom_gist.
-- Sur la table partitionnée feu, l'index est créé sur chaque partition.
CREATE INDEX IF NOT EXISTS province_geom_gist ON feuxsig.province USING GIST (geom);
CREATE INDEX IF NOT EXISTS commune_geom_gist  ON feuxsig.commune  USING GIST (geom);
CREATE INDEX IF NOT EXISTS douar_geom_gist    ON feuxsig.douar    USING GIST (geom);
CREATE INDEX IF NOT EXISTS foret_geom_gist    ON feuxsig.foret    USING GIST (geom);
CREATE INDEX IF NOT EXISTS route_geom_gist    ON feuxsig.route    USING GIST (geom);
CREATE INDEX IF NOT EXISTS caserne_geom_gist  ON feuxsig.caserne  USING GIST (geom);
CREATE INDEX IF NOT EXISTS plan_eau_geom_gist ON feuxsig.plan_eau USING GIST (geom);
CREATE INDEX IF NOT EXISTS feu_geom_gist      ON feuxsig.feu      USING GIST (geom);
ANALYZE feuxsig.province, feuxsig.commune, feuxsig.douar, feuxsig.foret, feuxsig.route,
        feuxsig.caserne, feuxsig.plan_eau, feuxsig.feu;
