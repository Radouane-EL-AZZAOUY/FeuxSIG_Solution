#!/usr/bin/env bash
# F1 · Import des casernes saisies à la main (donnees/casernes_complement.csv) · It1 · A
# Une ligne par caserne absente d'OSM : nom, latitude, longitude, source de l'information.
source "$(dirname "$0")/lib/commun.sh"
exiger_service db

executer_sql brut/casernes_complement.sql
importer_csv brut.casernes_complement donnees/casernes_complement.csv
