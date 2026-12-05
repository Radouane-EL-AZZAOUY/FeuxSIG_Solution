#!/usr/bin/env bash
# Exporte en PNG les diagrammes Mermaid des documents de docs/, pour le rapport et le diaporama.
#   scripts/exporter_diagrammes.sh                         tous les documents de docs/ (sous-dossiers compris)
#   scripts/exporter_diagrammes.sh docs/architecture.md    un seul document
# Un diagramme est exporté s'il est précédé, en début de ligne, d'un commentaire HTML « image: <chemin.png> »
# (chemin relatif au document) ; GitHub affiche le bloc mermaid et ignore le commentaire.
# Le rendu passe par un vrai navigateur (docs/diagrammes.html, web/capturer.mjs) : il sert aussi de contrôle de
# syntaxe, un diagramme que Mermaid refuse fait échouer l'export et l'image existante est gardée.
# Prérequis : Node 22 ou plus, Chrome ou Edge, accès Internet (Mermaid est chargé depuis un CDN).
source "$(dirname "$0")/lib/commun.sh"

command -v node > /dev/null || erreur "node absent : installer Node 22 ou plus"
documents=("$@")
[ ${#documents[@]} -gt 0 ] || mapfile -t documents < <(find docs -name '*.md' | sort)

temporaire=$(mktemp -d donnees/.diagrammes.XXXX)   # chemin relatif : lisible par node, même sous Windows
trap 'rm -rf "$temporaire"' EXIT
exportes=0
echecs=0
for doc in "${documents[@]}"; do
  case $doc in docs/*) ;; *) erreur "$doc : seuls les documents de docs/ sont rendus par docs/diagrammes.html" ;; esac
  while read -r image; do
    [ -n "$image" ] || continue
    cible="$(dirname "$doc")/$image"
    if sortie=$(node web/capturer.mjs docs/diagrammes.html "$temporaire/rendu.png" \
          --requete "doc=${doc#docs/}&image=$image" --pret 'document.body.dataset.pret' --attente 30000 \
          --element '#diagramme' --echelle 2 2>&1); then
      mkdir -p "$(dirname "$cible")"
      mv "$temporaire/rendu.png" "$cible"
      reussite "$cible"
      exportes=$((exportes + 1))
    else
      avertir "$cible : $(grep -v '^ÉCHEC' <<< "$sortie" | head -n 3)"
      echecs=$((echecs + 1))
    fi
  done < <(sed -n 's/^<!-- image: \([^ ]*\) -->.*/\1/p' "$doc")
done

[ "$echecs" -eq 0 ] || erreur "$echecs diagramme(s) en échec, $exportes exporté(s)"
reussite "$exportes diagramme(s) exporté(s)"
