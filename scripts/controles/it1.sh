#!/usr/bin/env bash
# It1 · Données réelles et modèle — critères d'acceptation (chargé par scripts/verifier.sh)
# Le contrôle « Sauvegarde » (restauration, mêmes chiffres) : scripts/tester_sauvegarde.sh it1

section 'It1 · Données réelles et modèle'
controle_valeur 'Province : une seule' 1 \
  "SELECT count(*) FROM feuxsig.province"
controle_vrai   'Qualité : chaque table non vide, 0 invalide, 0 vide, SRID 32629' \
  "SELECT bool_and(entites > 0 AND invalides = 0 AND vides = 0 AND srid = '32629') FROM analyses.rapport_qualite()"
controle_valeur 'Feux par année : une ligne par année de 2012 à 2025' 14 \
  "SELECT count(DISTINCT extract(year FROM date_acq)) FROM feuxsig.feu WHERE date_acq BETWEEN '2012-01-01' AND '2025-12-31'"
afficher        'feux par année' \
  "SELECT string_agg(annee || ' : ' || n, ' · ' ORDER BY annee)
   FROM (SELECT extract(year FROM date_acq)::int AS annee, count(*) AS n FROM feuxsig.feu GROUP BY 1) s"
controle_vrai   'Partitions : chaque feu dans la partition de son année' \
  "SELECT coalesce(bool_and(regexp_replace(tableoid::regclass::text, '^.*\.', '') = 'feu_' || extract(year FROM date_acq)), false)
   FROM feuxsig.feu"
controle_valeur 'Doublons : relancer le chargement des feux n ajoute aucune ligne' 0 \
  "SELECT feuxsig.charger_feux()"
controle_valeur 'Rattachement : douars sans commune' 0 \
  "SELECT count(*) FROM feuxsig.douar WHERE id_commune IS NULL"
controle_vrai   'Casernes : au moins une, source et référence connues' \
  "SELECT count(*) > 0 AND bool_and(reference IS NOT NULL) FROM feuxsig.caserne"
afficher        'casernes par source' \
  "SELECT string_agg(source || ' : ' || n, ' · ') FROM (SELECT source, count(*) AS n FROM feuxsig.caserne GROUP BY 1) s"
