#!/usr/bin/env bash
# Arma la web pública + la app web en dist/ (Sprint 10, docs/PUBLIC_WEB.md):
#   dist/            ← web_public/ (inicio, privacidad; HTML estático liviano)
#   dist/app/        ← app Flutter compilada para el navegador (--base-href /app/)
# Publicar en Cloudflare Pages:  npx wrangler pages deploy dist --project-name app-pasos
# Uso: scripts/build-public-web.sh [URL_DEL_BACKEND] [URL_DE_LA_WEB]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKEND_URL="${1:-https://app-pasos-za8s.onrender.com/api}"
WEB_URL="${2:-}"

rm -rf "$ROOT/dist"
mkdir -p "$ROOT/dist"
cp -R "$ROOT/web_public/." "$ROOT/dist/"

cd "$ROOT/app_pasos"
# MSYS_NO_PATHCONV: en Git Bash (Windows) evita que /app/ se vuelva "C:/Program Files/Git/app/".
MSYS_NO_PATHCONV=1 flutter build web --release --base-href /app/ \
  --dart-define=BACKEND_URL="$BACKEND_URL" \
  --dart-define=WEB_URL="$WEB_URL"
cp -R build/web "$ROOT/dist/app"

echo "Listo: $ROOT/dist ($(du -sh "$ROOT/dist" | cut -f1))"
