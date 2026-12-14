# Web pública y entradas atleta / coach (Sprint 10, fase 6a)

## Tres piezas, publicadas por separado

| Pieza | Qué es | Dónde vive |
|---|---|---|
| Web pública | HTML estático: inicio (qué es, cómo funciona, planes, preguntas) y privacidad. ~40 KB + 42 KB de fuentes | `web_public/` |
| App web | La misma app Flutter compilada para el navegador (sobre todo el Panel del coach). ~5 MB la primera visita, luego en caché | `app_pasos/` → `dist/app/` |
| App del celular | APK / Play Store, para los atletas | `app_pasos/` |

El backend sigue en Render. La web pública **no** se sirve desde el backend:
el plan gratis de Render se duerme y la portada tardaría 30–60 s en abrir.

## Entradas

- **Soy atleta** → `app/` (en Android, `androidUrl` de `config.js` si está puesto).
- **Soy coach** → `app/?entrada=coach`. `SplashScreen` lo detecta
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
`--dart-define=WEB_URL=https://…/`; en la app web se usa el mismo dominio.

## Publicar (Cloudflare Pages)

```bash
scripts/build-public-web.sh                     # arma dist/ (web + app en /app/)
npx wrangler pages deploy dist --project-name app-pasos
```

Se compila en la PC y se sube la carpeta (Cloudflare y Render no traen
Flutter). `_headers` pone caché larga a fuentes e íconos. Antes de publicar:

1. `web_public/config.js`: `apiUrl`, `appUrl` y `androidUrl` (Play Store o .apk).
2. `privacidad.html` es un **borrador**: completar los campos marcados
   (titular, RUC, dirección, correo, código de inscripción del banco de datos,
   región de los servidores, plazo de borrado) y revisarlo con un abogado.
3. Agregar el dominio a `CORS_ORIGINS` del backend en Render (si está vacío,
   acepta cualquier origen).
