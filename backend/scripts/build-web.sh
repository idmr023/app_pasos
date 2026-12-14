#!/usr/bin/env bash
# Compila la app web (Flutter) y la deja en backend/public/app, que el backend
# sirve en la raíz (https://<backend>/). Pensado para el "Build Command" de
# Render:   npm install && npm run build:web
#
# Si algo falla (descarga, memoria, compilación) NO rompe el deploy: avisa y
# el backend se publica igual, solo sin la app web. Ver docs/PANEL.md.
#
# Variables opcionales:
#   FLUTTER_VERSION  versión de Flutter (por defecto la probada: 3.50.3)
#   FLUTTER_HOME     carpeta de un Flutter ya instalado (si no, se descarga)
#   WEB_BACKEND_URL  URL de la API para la web (por defecto PUBLIC_BASE_URL/api,
#                    luego RENDER_EXTERNAL_URL/api, luego el backend de Render)
#   WEB_URL          web pública (Static Site, docs/PUBLIC_WEB.md) para los
#                    enlaces de Ayuda y Privacidad de la app; vacío = sin enlaces
set -uo pipefail

FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.3}"
BACKEND_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$BACKEND_DIR/../app_pasos"
OUT_DIR="$BACKEND_DIR/public/app"
SDK_DIR="${FLUTTER_HOME:-$HOME/.cache/flutter-sdk/flutter}"

base="${PUBLIC_BASE_URL:-${RENDER_EXTERNAL_URL:-https://app-pasos-za8s.onrender.com}}"
API_URL="${WEB_BACKEND_URL:-${base%/}/api}"

skip() {
  echo "[build-web] AVISO: $1. El backend se despliega igual, sin la app web."
  exit 0
}

[ -f "$APP_DIR/pubspec.yaml" ] || skip "no encuentro la app Flutter en $APP_DIR"

if [ ! -x "$SDK_DIR/bin/flutter" ]; then
  echo "[build-web] Descargando Flutter $FLUTTER_VERSION…"
  mkdir -p "$(dirname "$SDK_DIR")"
  url="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"
  curl -fsSL "$url" | tar -xJ -C "$(dirname "$SDK_DIR")" || skip "no se pudo descargar Flutter"
fi

export PATH="$SDK_DIR/bin:$PATH"
export CI=true FLUTTER_SUPPRESS_ANALYTICS=true
git config --global --add safe.directory "$SDK_DIR" >/dev/null 2>&1 || true
flutter --disable-analytics >/dev/null 2>&1 || true

cd "$APP_DIR" || skip "no pude entrar a $APP_DIR"
echo "[build-web] flutter pub get…"
flutter pub get || skip "falló flutter pub get"
echo "[build-web] Compilando la web contra $API_URL…"
flutter build web --release --no-web-resources-cdn --dart-define=BACKEND_URL="$API_URL" --dart-define=WEB_URL="${WEB_URL:-}" || skip "falló la compilación"

rm -rf "$OUT_DIR"
cp -r "$APP_DIR/build/web" "$OUT_DIR" || skip "no pude copiar el build"
# Mapas y símbolos de depuración: no hacen falta en producción.
find "$OUT_DIR" \( -name '*.map' -o -name '*.symbols' \) -delete
echo "[build-web] Listo: $(du -sh "$OUT_DIR" | cut -f1) en public/app (se sirve en /)"
