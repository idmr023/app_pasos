#!/usr/bin/env bash
# Publica la app web en GitHub Pages lanzando el workflow "web-pages.yml".
# Requiere GitHub CLI con sesión iniciada (gh auth login).
# Uso: bash scripts/publicar-web.sh
set -euo pipefail
command -v gh >/dev/null || { echo "Instala GitHub CLI: https://cli.github.com"; exit 1; }
gh workflow run web-pages.yml --ref main
echo "Publicación lanzada. Progreso:"
sleep 3
gh run list --workflow web-pages.yml --limit 1
echo "Para seguirla en vivo: gh run watch"
