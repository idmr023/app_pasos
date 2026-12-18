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

- **Soy atleta** → `appUrl` de `config.js` (la raíz del backend). En Android, si `androidUrl` está puesto, lleva a la sección **Descargar** (`#descargar`), o directo a Play Store si el enlace es de Play.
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
   (titular, RUC o DNI si aún no hay RUC, dirección, correo, código de
   inscripción del banco de datos, región de los servidores, plazo de borrado)
   y revisarlo con un abogado. Ya cubre lo que ve el coach (plan de comidas que
   él hace, solicitudes de cambio con su motivo), el aviso "no es consejo
   médico" (sección 4) y las medidas de seguridad (sección 8): si cambia lo que
   ve un coach o cómo se guarda la sesión, actualizar esas secciones.
3. Agregar el dominio de la Static Site a `CORS_ORIGINS` del backend (si está
   vacío, acepta cualquier origen). La web solo llama a `/api/health`.

## Eliminar la cuenta

Google Play y App Store piden poder eliminar la cuenta dentro de la app; Google
Play pide además un enlace web. Ese enlace es `eliminar-cuenta.html`.

- **App**: Perfil → Cuenta → Eliminar cuenta (`DeleteAccountScreen`). Pide la
  contraseña, llama a `POST /api/auth/delete-account {password}` y limpia el
  teléfono (`lib/services/local_data_cleaner.dart`).
- **Servidor**: `backend/services/accountDeletion.js`. `OWNED` son las
  colecciones que se borran enteras; `SHARED`, las que tienen tratamiento
  propio: los retos quedan para el rival (la apuesta se liquida o se
  devuelve), el club pasa a otro organizador o se borra si queda vacío, y las
  inscripciones a eventos quedan con el organizador sin vínculo a la cuenta.
- **409** si la persona está sola en un club con un evento próximo con
  inscritos: antes debe cancelarlo o sumar a alguien.
- **Modelo nuevo con datos de usuario**: agregarlo a `OWNED` o `SHARED`; si no,
  falla `tests/accountDeletion.test.js`. La prueba completa necesita MongoDB:
  `TEST_MONGODB_URI=mongodb://127.0.0.1:27017 node --test tests/accountDeletion.db.test.js`
  (crea una base temporal; no usar la de producción).

## Descargar la app (APK desde la web)

Mientras no esté en Play Store, la app Android se descarga desde la web. La
sección `#descargar` de `index.html` (y el enlace "Descargar" del menú) está
oculta hasta que `config.js` tenga `androidUrl`; `main.js` la muestra con
versión, tamaño y huella SHA-256 (`androidVersion`, `androidSize`,
`androidSha256`) y explica en 3 pasos el aviso de "origen desconocido". La
PWA no reemplaza al APK: el navegador pausa el GPS con la pantalla apagada y
no tiene GPS crudo, cola en disco ni recordatorios.

**Firma de release** (una sola vez). `android/app/build.gradle.kts` firma el
release con `android/key.properties` (fuera de git, plantilla en
`android/key.properties.example`); sin ese archivo cae a la clave debug con
un aviso en el build. Crear el keystore en tu PC:

```bash
keytool -genkey -v -keystore C:/Users/<tu-usuario>/claves/hybridpace-release.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias hybridpace
```

Guardar el `.jks` y las contraseñas en un gestor de contraseñas y en una copia
fuera de la PC: **si se pierden, la app ya instalada no se puede actualizar**
(ni el APK ni Play Store, salvo con Play App Signing). Nunca subirlos al repo.

**Publicar una versión**:

1. Subir `version:` en `app_pasos/pubspec.yaml` (el número tras `+` siempre
   crece; Android no instala encima una versión con número menor).
2. `flutter build apk --release --dart-define=BACKEND_URL=https://app-pasos-za8s.onrender.com/api --dart-define=WEB_URL=<url de la web>`
3. Renombrar `build/app/outputs/flutter-apk/app-release.apk` a
   `hybridpace.apk` y subirlo como asset de un **GitHub Release** (el repo
   tiene que ser público para que se descargue sin login). Así
   `…/releases/latest/download/hybridpace.apk` no cambia entre versiones.
4. Actualizar en `config.js` `androidVersion`, `androidSize` y
   `androidSha256` (`certutil -hashfile hybridpace.apk SHA256`).

Cuando esté en Play Store, poner en `androidUrl` el enlace de Play: el botón
pasa a "Abrir en Play Store" y "Soy atleta" va directo.
