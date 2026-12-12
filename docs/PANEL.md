# Panel de escritorio (organizadores, coaches y clubes)

App Pasos no tiene una app de escritorio aparte: es **la misma app Flutter**
con un layout de escritorio que se activa en pantallas anchas. Se usa desde el
navegador de la PC, se instala como **PWA** ("Instalar App Pasos" en Chrome o
Edge) o se compila como `.exe` de Windows. Mismo backend, mismo login y mismos
datos que el celular.

## Layout

| Ancho | Navegación | Contenido |
|---|---|---|
| < 900 px (`Breakpoints.wide`) | `NavigationBar` inferior, 5 pestañas | Como siempre |
| ≥ 900 px | `DesktopSideNav` (menú lateral de 232 px) | Pestañas móviles centradas a 760 px (`Breakpoints.content`); las del Panel a pantalla completa |

- `lib/config/breakpoints.dart`: puntos de corte.
- `lib/widgets/desktop_side_nav.dart`: menú lateral (filo naranja e ícono en
  acento en el destino activo, secciones en mono). Sigue `docs/DESIGN.md`.
- `MainShell`: `MainShell.tabClubs = 5` existe **solo en escritorio** (sección
  *Panel*). Si la ventana se achica estando ahí, vuelve a Perfil, donde los
  clubes siguen en *Comunidad*. `_fullWidthTabs` define qué pestañas no se
  centran.
- Login, registro y recuperar contraseña se limitan a 480 px de ancho.

## Panel de clubes (`lib/screens/panel/club_panel_screen.dart`)

Tres columnas: mis clubes (con rol y avance del mes) · detalle del club
(`ClubDetailScreen(embedded: true)`: meta, reto solidario, en vivo, salidas,
ranking) · miembros y organizadores (`ClubMembersList`, solo si el área de
contenido mide ≥ 1100 px; si no, el menú del club abre `ClubMembersScreen`).
Los diálogos de crear/unirse son `showCreateClubDialog` / `showJoinClubDialog`
(compartidos con la pantalla móvil).

## Roles de club (`backend/utils/clubRoles.js`)

| Rol | Quién | Puede |
|---|---|---|
| `owner` (Creador) | quien creó el club | todo + nombrar/quitar organizadores |
| `admin` (Organizador) | coach, capitanes (máx. 10, `Club.admins`) | editar metas y reto solidario; luego, gestionar salidas, eventos e inscritos |
| `member` (Miembro) | corredores | ver, apuntarse a salidas, programar salidas |

- Si el creador sale del club, lo hereda el primer organizador (o el primer
  miembro). Un organizador que sale deja de serlo.
- API: `GET /api/clubs` y `GET /api/clubs/:id` devuelven `role` (y el detalle
  `canManage`; el ranking trae `role` por persona). `GET /api/clubs/:id/members`
  → `{ myRole, members: [{ _id, name, username, avatar, role }] }`.
  `PUT /api/clubs/:id/admins/:userId { admin: true|false }` (solo el creador).
  `PUT /api/clubs/:id` acepta dueño **o** co-admin.
- Tests: `backend/tests/clubRoles.test.js`, `app_pasos/test/desktop_panel_test.dart`.

## Publicar la versión web (PWA)

```bash
cd app_pasos
flutter build web --release --dart-define=BACKEND_URL=https://app-pasos-za8s.onrender.com/api
# Resultado en build/web → súbelo a Firebase Hosting, Netlify, Vercel o GitHub Pages.
# En GitHub Pages (https://<usuario>.github.io/app_pasos/) agrega --base-href /app_pasos/
```

- El dominio donde quede la web debe estar en `CORS_ORIGINS` del backend en
  Render (si `CORS_ORIGINS` está vacío, el backend acepta cualquier origen).
- `web/manifest.json` e `index.html` ya tienen nombre, colores (`#0B0B0C`),
  idioma y los íconos generados del logo (`web/icons/`, `favicon.png`).
- La instalación como app pide HTTPS (todos esos hostings lo dan).

## Hoja de ruta

| Fase | Contenido | Estado |
|---|---|---|
| 0 | Layout de escritorio, PWA, Panel de clubes, roles de club | ✅ |
| 1 | Salidas recurrentes (martes/jueves 6am), punto de encuentro en mapa, ruta GPX, grupos por ritmo, cupo, check-in de asistencia, historial de asistencia | Pendiente |
| 2 | Eventos con inscripción: formulario configurable, link público sin app, comprobante Yape/Plin, inscritos exportables, dorsales, check-in QR, resultados | Pendiente |
| 3 | Tracking avanzado en escritorio: mapa multi-corredor en vivo, comparar carreras, dashboard del club | Pendiente |
| 4 | Panel del coach: carga y cumplimiento por alumno, planes por grupo | Pendiente |
| 5 | Nutrición y peso | Pendiente |

Datos personales en inscripciones (DNI, salud, contacto de emergencia): pedir
consentimiento explícito y publicar una política de privacidad (Ley 29733).
