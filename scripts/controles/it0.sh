#!/usr/bin/env bash
# It0 · Socle technique — critères d'acceptation 1 à 6 (chargé par scripts/verifier.sh)

kafka_topic_conforme() {
  local description
  description=$(kafka_topics --describe --topic "$KAFKA_TOPIC") &&
    grep -q "PartitionCount: $KAFKA_PARTITIONS" <<< "$description" &&
    grep -q "retention.ms=$KAFKA_RETENTION_MS" <<< "$description"
}

outils_import_presents() {
  gdal ogr2ogr --version | grep -q 'GDAL 3\.' &&
    gdal ogrinfo --formats | grep -q 'PostgreSQL' &&
    gdal ogrinfo --formats | grep -q 'OSM' &&
    raster2pgsql -G | grep -q GTiff
}

sedona_repond() {
  docker compose exec -T sedona python3 /opt/workspace/sedona/test_sedona.py 2>&1 | grep -q 'POINT (1 2)'
}

section 'It0 · Socle technique'
controle_vrai   '1 PostGIS complet : RASTER et PROTOBUF (ST_AsMVT en It6)' \
  "SELECT postgis_full_version() LIKE '%RASTER%' AND postgis_full_version() LIKE '%PROTOBUF%'"
controle_valeur '2 raster fonctionnel' 7 \
  "SELECT ST_Value(ST_AddBand(ST_MakeEmptyRaster(1, 1, 0, 0, 1, -1, 0, 0, 32629), '8BUI'::text, 7, 0), 1, 1, 1)"
controle_valeur '3 schémas brut, feuxsig et analyses' 3 \
  "SELECT count(*) FROM pg_namespace WHERE nspname IN ('brut', 'feuxsig', 'analyses')"
controle "4 Kafka : topic $KAFKA_TOPIC, $KAFKA_PARTITIONS partitions, rétention 7 jours" kafka_topic_conforme
controle '5 outils d import : GDAL 3.x (PostgreSQL, OSM), raster2pgsql (GTiff)' outils_import_presents
controle '6 Sedona : ST_Point(1, 2) renvoie POINT (1 2)' sedona_repond
