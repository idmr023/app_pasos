# Web pública y entradas atleta / coach (Sprint 10, fase 6a)

## Tres piezas, publicadas por separado

| Pieza | Qué es | Dónde vive |
|---|---|---|
| Web pública | HTML estático: inicio (qué es, cómo funciona, planes, preguntas) y privacidad. ~40 KB + 42 KB de fuentes | `web_public/` |
| App web | La misma app Flutter compilada para el navegador (sobre todo el Panel del coach). ~5 MB la primera visita, luego en caché | El backend de Render la sirve en `/` (`backend/scripts/build-web.sh`, ver `docs/PANEL.md`) |
| App del celular | APK / Play Store, para los atletas | `app_pasos/` |

La web pública **no** se sirve desde el backend: el plan gratis de Render se
duerme y la portada tardaría 30–60 s en abrir. Va en una **Static Site** de
Render (CDN, no se duerme) que publica `web_public/` tal cual, sin compilar.

## Entradas

- **Soy atleta** → `appUrl` de `config.js` (la raíz del backend; en Android, `androidUrl` si está puesto).
- **Soy coach** → `appUrl?entrada=coach`. `SplashScreen` lo detecta
  (`isCoachEntry`, `lib/screens/coach_entry.dart`; también `#/coach`):
  sin sesión abre `LoginScreen(coach: true)` ("Panel del coach"); con sesión, o
  tras entrar, marca la cuenta como coach (`POST /api/auth/coach`) y abre el
  Panel (`MainShell(initialTab: tabCoachPanel)` en escritorio; en el celular,
  Inicio con `CoachHomeScreen` encima). Crear cuenta desde ahí la crea como
  coach (`accountType: 'coach'`).
- Misma cuenta y mismo backend: un coach puede entrar por "Soy atleta" para
  correr. Los roles de club (creador/organizador) siguen siendo permisos dentro
  del club, aparte de `accountType`.
- La prueba gratis y el cobro a coaches son del S11: hoy `accountType` no
  limita nada.

`User.accountType` (`athlete` | `coach`, por defecto `athlete`) + `coachSince`.
Viaja en login/registro/perfil (`userView` en `routes/auth.js`) y en
`User.accountType` / `isCoach` en Flutter.

La web despierta el backend al abrirse (`main.js` hace `GET /api/health`), así
cuando la persona entra a la app ya responde.

La app enlaza a la web (Perfil → Cuenta → Ayuda / Privacidad) si conoce su URL:
`--dart-define=WEB_URL=https://…/`. El build web del backend la toma de la
variable `WEB_URL` del servicio en Render; para el APK, pásala al compilar.

## Publicar (Render)

**Web pública** — Static Site en la misma cuenta que el backend:

| Campo | Valor |
|---|---|
| Repositorio / rama | `idmr023/app_pasos` · `main` (auto-deploy) |
| Build Command | `echo "web estática"` (no compila nada) |
| Publish Directory | `web_public` |
| Headers (opcional) | `/fonts/*` → `Cache-Control: public, max-age=31536000, immutable` |

**App web** — en el servicio del backend: Build Command
`npm install && npm run build:web` y la variable `WEB_URL` con la URL de la
Static Site (para los enlaces de Ayuda y Privacidad).

Antes de anunciarla:

1. `web_public/config.js`: `appUrl` (si el backend cambia de dominio) y
   `androidUrl` (Play Store o .apk). Si cambia `appUrl`, cambia también los
   `href` de `index.html` (sirven sin JavaScript).
2. `privacidad.html` es un **borrador**: completar los campos marcados
   (titular, RUC, dirección, correo, código de inscripción del banco de datos,
   región de los servidores, plazo de borrado) y revisarlo con un abogado.
3. Agregar el dominio de la Static Site a `CORS_ORIGINS` del backend (si está
   vacío, acepta cualquier origen). La web solo llama a `/api/health`.
