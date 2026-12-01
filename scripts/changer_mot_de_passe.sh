#!/usr/bin/env bash
# Applique à la base le mot de passe POSTGRES_PASSWORD du .env.
# PostgreSQL ne lit POSTGRES_PASSWORD qu'à la création du volume pgdata : après avoir changé le mot de passe
# dans .env, lancer ce script (la connexion locale au conteneur, elle, ne demande pas de mot de passe).
# Le mot de passe passe par une variable d'environnement, jamais dans la ligne de commande de psql.
source "$(dirname "$0")/lib/commun.sh"
exiger_service db

if mot_de_passe_accepte; then
  reussite "la base accepte déjà le mot de passe du .env"
  exit 0
fi
docker compose exec -T -e NOUVEAU_MDP="$POSTGRES_PASSWORD" db \
  psql -X -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d postgres <<SQL
\getenv mdp NOUVEAU_MDP
ALTER ROLE "$POSTGRES_USER" PASSWORD :'mdp';
SQL
mot_de_passe_accepte || erreur "le mot de passe n'a pas pu être appliqué"
reussite "mot de passe du .env appliqué au rôle $POSTGRES_USER ; relancer scripts/configurer_service_pg.sh pour QGIS"
