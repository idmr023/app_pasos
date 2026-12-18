# Panel de escritorio (organizadores, coaches y clubes)

HybridPace no tiene una app de escritorio aparte: es **la misma app Flutter**
con un layout de escritorio que se activa en pantallas anchas. Se usa desde el
navegador de la PC, se instala como **PWA** ("Instalar HybridPace" en Chrome o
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

## Salidas grupales (fase 1)

Colecciones `OutingSeries` (salida recurrente: días, hora local, plantilla) y
`ClubOuting` (cada salida concreta: punto de encuentro con coordenadas, ruta
`[[lat, lng]]` ≤ 1500, grupos de ritmo, cupo, `rsvps` con grupo y `checkins`).
Lógica pura en `backend/utils/outingSchedule.js`; base de datos en
`backend/services/clubOutings.js`; rutas en `backend/routes/clubOutings.js`
(montadas en `/api/clubs/:id`).

- **Recurrentes** (solo organizadores, máx. 20 activas): `{ weekdays: [0-6]
  (0 = domingo), time: "HH:MM", tzOffsetMin, until? }`. Al listar salidas se
  generan las de los próximos 14 días (`syncClubOutings`, idempotente por el
  índice único `{ series, date }`). "Dejar de repetir" desactiva la serie y
  cancela las futuras; las pasadas y su asistencia quedan.
- **Únicas**: cualquier miembro (máx. 30 programadas). Editar/cancelar: quien la
  creó u organizadores. Editar una recurrente con `applyToSeries` cambia la
  plantilla y las próximas sin inscritos.
- **Inscripción**: `POST …/rsvp { going, paceGroup }` (sin `going` alterna, como
  la APK anterior). Cupo lleno → 400. Cambiar de grupo no ocupa otro cupo.
- **Asistencia**: el corredor marca "Llegué" de 1 h antes a 3 h después de la
  hora, a ≤ 300 m del punto si tiene coordenadas (GPS). El organizador pasa
  lista (`{ userId, present }`) hasta 7 días después. Quien llega sin
  inscribirse queda inscrito.
- **Resumen de asistencia** (`GET /attendance?weeks=8`, organizadores):
  asistencias, inscripciones, faltas (solo en salidas donde se pasó lista: si
  nadie marcó, no se sabe quién fue), % y última asistencia.
- **Migración**: las salidas antiguas embebidas en `Club.outings` pasan a
  `ClubOuting` la primera vez que se listan. `GET /clubs/:id` sigue devolviendo
  `outings` con `meetingPoint` (texto), `attendees` y `going` para las APK
  anteriores, más los campos nuevos.

| Endpoint (`/api/clubs/:id/…`) | Qué hace |
|---|---|
| `GET outings[?past=true&weeks=8]` | Próximas (genera recurrentes) o pasadas |
| `POST outings` | Crear única o recurrente (`recurrence`) |
| `GET/PUT/DELETE outings/:oid` | Detalle con ruta e inscritos (`people`) / editar / cancelar |
| `POST outings/:oid/rsvp` | Voy / ya no voy + grupo de ritmo |
| `POST outings/:oid/checkin` | "Llegué" con GPS, o pasar lista (organizador) |
| `GET series`, `DELETE series/:sid` | Recurrentes activas / dejar de repetir |
| `GET attendance?weeks=` | Asistencia por miembro |

App (`lib/screens/run_features/outings/`): `OutingFormScreen` (crear/editar,
mapa para tocar el punto, "Mi ubicación", importar .gpx, días de la semana,
grupos sugeridos, cupo; a dos columnas en escritorio), `OutingDetailScreen`
(mapa, "Cómo llegar" en Google Maps, elegir grupo, "Llegué", lista por grupo
con casillas para pasar lista), `ClubOutingsScreen` (Próximas · Pasadas ·
Recurrentes), `OutingTile`, `ClubAttendanceList`. En el Panel, la columna
derecha tiene pestañas *Miembros · Asistencia* para organizadores.

Tests: `backend/tests/outingSchedule.test.js`, `app_pasos/test/club_outings_test.dart`.

## Eventos con inscripción (fase 2)

Reemplaza al formulario de Google: el club crea el evento en la app y comparte
un enlace público (`https://<backend>/e/<slug>`) donde cualquiera se inscribe
**sin cuenta ni app**. Colecciones `ClubEvent` (categorías con precio, cupo,
edad mínima y dorsal inicial; datos de pago; preguntas extra; deslinde),
`EventRegistration` (código de 8 caracteres, estado, datos, pago, dorsal,
check-in) y `PaymentProof` (imagen del comprobante, ≤ 1,5 MB, aparte para no
cargarla en las listas). Lógica pura en `backend/utils/eventRegistration.js`;
base de datos en `backend/services/clubEvents.js`; rutas del organizador en
`backend/routes/clubEvents.js` (montadas en `/api/clubs/:id`), públicas en
`backend/routes/publicEvents.js` (`/api/public`); página en
`backend/public/event.html` (HTML + JS sin dependencias, textos con
`textContent`).

- **Estados del evento**: `draft` (solo organizadores) → `published` →
  `closed` (cerrar/reabrir) o `cancelled` (DELETE; las inscripciones quedan).
  Las inscripciones cierran en `registrationClosesAt` o al empezar el evento.
- **Inscripción**: valida DNI (8 dígitos), CE/pasaporte, correo, celular, edad
  el día del evento ≥ `minAge`, contacto de emergencia distinto, talla,
  preguntas obligatorias, deslinde y autorización de datos (Ley 29733, se
  guarda `consentAt`). Un documento por evento (índice único parcial sobre las
  inscripciones activas → 409). Cupo por categoría.
- **Pago**: gratis → `confirmed`. Con precio → `pending_payment`; la persona
  informa método + n.° de operación y/o foto (comprimida a JPEG en el
  navegador) → `payment_review`; el organizador ve la foto y aprueba
  (`confirmed`) o rechaza con motivo (`rejected`, puede reenviar). No hay
  pasarela: el dinero va directo al Yape/Plin del club.
- **Consulta**: código + documento (`/e/<slug>/r/<código>`; el navegador lo
  recuerda). Solo con el código no se ven datos. QR (`qr.svg`) = el código.
- **Dorsales**: `POST bibs` numera las confirmadas sin dorsal, por categoría
  desde `bibStart` (o seguidos), por orden de confirmación; a mano con PATCH.
  Índice único `{ event, bib }`.
- **Check-in / entrega de kit**: el organizador escribe el código, el dorsal o
  lo lee un lector de QR USB (escribe el código + Enter). Acepta también el
  enlace completo. Solo confirmadas. No hay lector con cámara en la app (aún).
- **Exportar**: CSV para Excel (BOM UTF-8, celdas que empiezan con `= + - @`
  se escapan para evitar fórmulas).
- **Límites**: 15 inscripciones por hora y 60 consultas cada 15 min por IP; 20
  eventos abiertos por club; 10 categorías; 10 preguntas extra.

| Endpoint | Qué hace |
|---|---|
| `GET/POST /api/clubs/:id/events` | Eventos del club (+ `mine` del usuario) / crear (organizadores) |
| `GET/PUT/DELETE …/events/:eid` | Detalle (+ `stats` para organizadores) / editar o cambiar estado / cancelar |
| `GET …/events/:eid/registrations?status=&category=&q=` | Inscritos (busca nombre, DNI, código, correo o dorsal) |
| `PATCH …/registrations/:rid` | `{ status, note, bib }`: aprobar, rechazar, anular, reactivar, dorsal |
| `GET …/registrations/:rid/proof` | Comprobante `{ contentType, data }` (base64) |
| `POST …/events/:eid/bibs` | Asignar dorsales |
| `POST …/events/:eid/checkin` | `{ code \| bib, undo? }` |
| `GET …/events/:eid/export` | `{ csv, filename }` |
| `GET /api/public/events/:slug` | Evento público (no borradores) con cupos |
| `POST /api/public/events/:slug/register` | Inscribirse |
| `GET /api/public/registrations/:code?doc=` | Mi inscripción |
| `POST /api/public/registrations/:code/payment` | `{ doc, method, operationCode, proof? }` |
| `GET /api/public/registrations/:code/qr.svg?doc=` | QR de la inscripción |

App (`lib/screens/run_features/events/`): `ClubEventsSection` (en el detalle
del club y en el Panel), `EventFormScreen` (categorías, pago, talla, preguntas,
deslinde; publicar copia el enlace), `EventManageScreen` (resumen, check-in,
cupos por categoría, inscritos con filtros y búsqueda, dorsales, exportar;
dos columnas en escritorio) y `RegistrationDialog` (datos, comprobante,
aprobar/rechazar/anular/dorsal). El corredor que toca un evento abre la
página pública (con su inscripción si ya tiene una).

Tests: `backend/tests/eventRegistration.test.js`, `app_pasos/test/club_events_test.dart`.

## Tracking avanzado (fase 3)

Tres vistas pensadas para escritorio (también funcionan en el celular):

- **Mapa en vivo del club** (`lib/screens/panel/club_live_map_screen.dart`,
  botón *Mapa en vivo / En vivo (N)* en el detalle del club): todos los
  miembros con una carrera pública activa, cada uno con su color, recorrido,
  km, ritmo de los últimos 5 min y tiempo; "Sin señal" si no llegan puntos
  hace 2 min. Tocar un corredor lo sigue en el mapa; *Ver* abre su sala de
  espectador. Consulta cada 15 s: la primera vez recibe el recorrido completo
  (muestreado a ≤ 400 puntos) y luego solo los puntos nuevos (`since` +
  `known`); `mergeLiveRunners` los une en el cliente (≤ 2000 por corredor).
- **Dashboard del club** (`lib/screens/panel/club_dashboard_screen.dart`,
  botón *Dashboard*): últimos 28 días vs los 28 anteriores (km, carreras,
  corredores activos, ritmo medio), km por semana (8 semanas a 1 año), mapa
  de calor día × hora de inicio (para programar salidas), distancias típicas,
  tabla de miembros ordenable (km, carreras, constancia = semanas con al
  menos una carrera, ritmo, más larga, última, tendencia) y, solo para
  organizadores, quién no corre hace 21 días o más.
- **Comparar carreras** (`lib/screens/tracking/run_compare_screen.dart`;
  en escritorio es la pestaña *Comparar carreras* del menú; en el celular, el
  botón ⇄ del detalle de una carrera): hasta 3 carreras propias o públicas de
  compañeros de club/retos. Resumen (tiempo total y en movimiento, ritmo, km
  más rápido, desnivel), rutas superpuestas, ritmo por km, **fantasma**
  (segundos adelante/atrás de la primera carrera en cada punto), altitud y
  parciales lado a lado con la diferencia por km.

Lógica pura en `backend/utils/runCompare.js` (`analyzeTrack`, `gapSeries`;
usa `cumulativeTrack`, que ahora conserva la altitud), `backend/utils/clubLive.js`
(`liveRunner`) y `backend/utils/clubDashboard.js` (`clubDashboard`); rutas en
`backend/routes/clubInsights.js` (montadas en `/api/clubs/:id`) y
`GET /api/runs/compare` en `backend/routes/runs.js`.

| Endpoint | Qué hace |
|---|---|
| `GET /api/clubs/:id/live?since=&known=` | Miembros corriendo ahora; completo para los que el cliente no conoce, incremental para los demás |
| `GET /api/clubs/:id/dashboard?weeks=12&tz=-300` | Agregados del club (`inactive` solo para organizadores) |
| `GET /api/runs/compare?codes=A,B,C` | Análisis de 1–3 carreras + `gaps` frente a la primera |

Tests: `backend/tests/clubInsights.test.js`, `app_pasos/test/club_insights_test.dart`.

## Panel del coach e importación con IA (fase 4)

### Importación unificada (`POST /api/import`)

Ya no se muestra un formato para llenar. El usuario toca **Copiar prompt**,
lo pega en su IA (ChatGPT, Claude, Gemini…) junto con su entrenamiento tal
como lo tenga (hoja, PDF, foto, texto) y pega aquí la respuesta. Un solo
pegado trae tres partes opcionales que se separan solas
(`backend/services/bundleImport.js`):

| Parte | Qué es | Dónde se guarda |
|---|---|---|
| `plan` | Plan de carrera día a día. Un día puede ser correr **+ gimnasio** (`"gym": "Pierna"` → `TrainingPlan.sessions[].gymRoutine`); los días solo de gym no entran al plan de km | Plan activo (`source: 'imported'`) |
| `gym` | Rutinas de gimnasio | Rutinas, por el mismo emparejado con el catálogo e imágenes que el CSV (`services/routineImport.js`) |
| `runs` | Rutinas de correr (series, tempo…) | `RunWorkout` (si el nombre existe, se omite) |

- La respuesta de la IA puede venir con texto alrededor, bloque ` ```json `,
  comillas tipográficas o comas finales: `extractJson` lo limpia.
- Si lo pegado no es JSON, se sigue aceptando lo de antes: filas de la hoja
  del plan o el CSV de rutinas.
- Vista previa con un interruptor por parte; "Revisar ejercicios" abre el
  emparejado ejercicio por ejercicio (`RoutineImportScreen(initialText:)`).
- App: `lib/screens/import/smart_import_screen.dart` (desde Gimnasio →
  Importar, Rutinas de correr, Plan de carrera y Coach de maratón).
  Reemplaza a la antigua pantalla "Importar mi hoja de plan".

| Endpoint | Qué hace |
|---|---|
| `GET /api/import/prompt?only=plan\|gym\|runs&tz` | El prompt (con la fecha de hoy) |
| `POST /api/import` `{text, preview?, include?: {plan, gym, runs}, raceName?, raceDate?, goalKm?, tzOffsetMin?}` | Vista previa o guardar las partes incluidas |

### Grupos de entrenamiento y panel del coach

`TrainingGroup` (`backend/models/TrainingGroup.js`): grupos dentro de un club
("Maratón 2027", "Principiantes 10K") con coaches, atletas y un plan.

| Quién | Puede |
|---|---|
| Organizadores del club | Crear y borrar grupos, nombrar coaches (miembros del club) |
| Coaches del grupo | Editarlo, subir/actualizar su plan (mismo flujo del prompt) y ver el panel de atletas |
| Miembros del club | Unirse (aceptan que los coaches vean su carga y cumplimiento), seguir el plan, salir |

- **Seguir el plan** crea el plan activo del atleta (`source: 'coach'`,
  `group`). Cuando el coach lo actualiza, a quienes lo siguen les llega la
  versión nueva y se conserva lo hecho (`mergeGroupPlan`: el pasado marcado
  no se reescribe; lo futuro toma la versión nueva sin perder lo ya hecho).
  Salir del grupo o quitar el plan deja la copia del atleta, sin sincronizar.
- **Panel** (`utils/coachPanel.js`): por atleta, km de 6 semanas (lunes
  local), riesgo de lesión/ACWR (`assessInjuryRisk`), ritmo medio, km de 28
  días, días sin correr y cumplimiento (global, 14 días y km de la semana
  planificados vs hechos; antes del día en que empezó a seguir el plan solo
  cuenta lo hecho). Avisos ordenados: riesgo alto/moderado, ≥ 10 días sin
  correr, ≥ 3 sesiones seguidas sin hacer, cumplimiento < 60 % en 14 días, no
  sigue el plan del grupo.
- App: `lib/screens/panel/coach_panel_screen.dart`: pestaña de escritorio
  **Panel del coach** (`MainShell.tabCoachPanel = 7`: mis grupos de todos mis
  clubes + panel del elegido, tabla de atletas y ficha al tocar) y
  `ClubGroupsCard` en el detalle del club (unirse, seguir plan, salir, abrir
  el panel; en móvil el panel se abre desde aquí).

| Endpoint | Qué hace |
|---|---|
| `GET /api/clubs/coaching` | Grupos que dirijo (coach u organizador) en todos mis clubes |
| `GET/POST /api/clubs/:id/groups` | Listar (con `isMember`, `following`, `canCoach`) / crear (organizadores) |
| `PUT/DELETE /api/clubs/:id/groups/:gid` | Editar (coach) / borrar (organizadores) |
| `POST …/groups/:gid/join` · `POST …/leave` | Unirse / salir |
| `PUT …/groups/:gid/coaches/:userId` `{coach}` | Nombrar o quitar coach (organizadores) |
| `PUT …/groups/:gid/plan` `{text, preview?}` · `DELETE …/plan` | Subir/actualizar el plan (sincroniza a quienes lo siguen) / quitarlo |
| `POST …/groups/:gid/plan/follow` | El plan del grupo pasa a ser mi plan |
| `GET …/groups/:gid/athletes?tz` | Panel: `summary` + `athletes` (carga, cumplimiento, avisos) |

Tests: `backend/tests/coachPanel.test.js`, `app_pasos/test/coach_panel_test.dart`.

## Cerrar pendientes 1–3 (Sprint 6)

### Resultados y tiempos del evento

- El organizador abre **Resultados y tiempos** en la gestión del evento
  (`event_results_screen.dart`) y pega la planilla del cronometraje: un dorsal
  y su tiempo por línea (`101 42:59`, `#102 1:02:03`, `103 DNF`, `DNS`, `DQ`,
  "no largó"…). **Revisar** muestra qué dorsales se reconocen, cuáles no existen
  y qué líneas se saltaron; **Guardar** los aplica (se puede cargar por partes;
  si un dorsal se repite vale la última línea).
- Clasificación por categoría: puesto (empates comparten puesto), puesto por
  género, ritmo y diferencia con el primero; DNF/DNS/DQ al final sin puesto.
  Tocar una fila permite corregir el tiempo o quitarlo.
- Solo inscripciones **confirmadas** tienen resultado. Los resultados quedan
  privados hasta que el organizador activa **Publicados en la página**: entonces
  `/e/:slug` muestra una pestaña por categoría con buscador, y cada inscrito ve
  su tiempo en su página `/e/:slug/r/:código`. La vista pública solo trae
  nombre, dorsal, sexo, tiempo, ritmo y puestos (nunca DNI, correo ni código).
- Lógica pura en `backend/utils/eventResults.js` (tests:
  `backend/tests/eventResults.test.js`).

| Endpoint | Qué hace |
|---|---|
| `GET /api/clubs/:id/events/:eid/results` | Clasificación (organizadores) + `pending` (con dorsal y sin tiempo) |
| `PUT …/events/:eid/results` `{text, preview?}` | Revisar / guardar la planilla |
| `POST …/events/:eid/results/publish` `{published}` | Publicar u ocultar en la página |
| `PATCH …/registrations/:rid` `{result: {status, time} \| null}` | Corregir un resultado |
| `GET /api/public/events/:slug/results` | Resultados publicados (404 si no) |

### Evento en vivo (mapa público y tiempos por GPS)

Para carreras pequeñas sin chip: todos los corredores en un mapa público, la
familia busca por dorsal y anima, y el tiempo sale del GPS.

- **Organizador** (tarjeta *Seguimiento en vivo* en la gestión del evento,
  `event_live_card.dart`): activar; ruta `.gpx` opcional (fija salida = primer
  punto y meta = último); **Salida aquí** / **Meta aquí** con el GPS del celular;
  **Dar la largada** (reloj oficial, se puede borrar); copiar el enlace
  `/e/:slug/vivo`; **Calcular tiempos por GPS** (recalcula todo, p. ej. si la
  largada se marcó tarde). La página `/e/:slug` muestra el aviso del vivo.
- **Corredor**: Correr → **Correr un evento (con dorsal)** con el código de
  inscripción + documento (igual que en la web). Solo inscripciones
  confirmadas, desde 12 h antes hasta 24 h después de la hora del evento. La
  primera vez la inscripción queda vinculada a su cuenta (otra cuenta → 403).
  La carrera es pública, se titula `Evento · #dorsal`, trae la ruta del evento y
  al cerrar muestra el tiempo oficial.
- **Público** (`public/event-live.html`, sin app): mapa con un pin por dorsal,
  recorridos, salida/meta y ruta; lista *En carrera* (por km) / *Llegaron* (por
  tiempo) / *Sin terminar*; buscador por dorsal o nombre, filtro por categoría y
  enlace `?dorsal=1001` que centra en ese corredor. **Animar** abre
  `/track/:code` (chat y ánimos de siempre). Solo nombre corto ("Ana P."),
  dorsal y categoría: nunca el nombre completo ni el documento. Consulta cada
  15 s, incremental (`since`/`known`, como el mapa del club).
- **Tiempo por GPS** (`gpsRaceTime` en `backend/utils/eventLive.js`): salida
  neta = último punto dentro del radio de salida (60 m) antes de dejarla, solo
  en el primer km; llegada = primer punto en el radio de meta tras cubrir ≥ 80 %
  de los km de la categoría (sin meta: al completar los km, interpolado).
  Oficial = desde la largada si la hay (si no, el neto). Ignora fixes > 50 m.
  Se calcula al cerrar la carrera (`runPostProcess` → `services/eventLive.js`);
  si corrió dos veces vale el mejor. Un tiempo cargado o quitado a mano
  (`result.source: 'manual'`) nunca se reemplaza. Revisar y publicar como
  siempre en **Resultados y tiempos**.

| Endpoint | Qué hace |
|---|---|
| `PUT /api/clubs/:id/events/:eid/live` `{enabled?, start?, finish?, route?, radiusM?, startedAt?: 'now' \| ISO \| null}` | Configurar el vivo (organizadores) |
| `POST …/events/:eid/results/gps` | Recalcular tiempos por GPS → `{saved, skippedManual, notFinished, runs}` |
| `POST /api/tracking/create` `{eventRegistration: {code, doc}}` | Carrera vinculada al evento → `roomCode` + `event {title, slug, bib, plannedRoute}` |
| `GET /api/public/events/:slug/live?since&known` | Mapa público (límite propio 400/15 min por IP) |

Tests: `backend/tests/eventLive.test.js`.

### Correo de confirmación

Al inscribirse (gratis → "confirmada"; con precio → datos de pago), al subir el
comprobante, y cuando el organizador confirma, rechaza (con el motivo y los
datos para volver a pagar) o anula, el inscrito recibe un correo con el enlace
a su inscripción y su QR. Si el correo falla, la inscripción sigue igual (no se
reintenta) y en el log solo queda el proveedor y el código de error, nunca el
correo ni el nombre. Plantillas: `backend/utils/eventEmails.js`; envío:
`backend/services/mailer.js` (API HTTP, sin dependencias nuevas).

Variables de entorno del backend (Render → Environment):

| Variable | Valor |
|---|---|
| `BREVO_API_KEY` **o** `RESEND_API_KEY` | Clave del proveedor (sin ella no se envían correos) |
| `EMAIL_FROM` | Remitente verificado en el proveedor, ej. `inscripciones@tudominio.pe` |
| `EMAIL_FROM_NAME` | Nombre visible (por defecto "HybridPace") |
| `EMAIL_PROVIDER` | `brevo` o `resend` (opcional: se deduce de la clave) |
| `PUBLIC_BASE_URL` | URL pública del backend para los enlaces, ej. `https://app-pasos-za8s.onrender.com` (si falta, se usa la del request) |

Brevo tiene plan gratis de 300 correos/día: crear cuenta → *Senders* →
verificar el remitente (o el dominio) → *SMTP & API* → crear clave API.

### Recordatorios de salidas

`GET /api/clubs/my-outings?days=14` devuelve las salidas próximas (no
canceladas) de todos mis clubes a las que dije "voy". La app
(`lib/services/outing_reminders.dart`) programa notificaciones locales en el
canal "Salidas del club": la **noche anterior a las 20:00** si la salida es
antes de las 10:00 (si no, 2 h antes) y **1 h antes** ("al llegar, marca
Llegué"). Se reprograman al abrir la app y al cambiar el RSVP; tocar la
notificación abre la salida. Usan ids 5000–5999 para no borrar los
recordatorios del coach (1000–4999). Solo Android/iOS.

### Lector QR con cámara

En el celular, el check-in del evento tiene **Escanear QR con la cámara**
(`qr_scan_screen.dart`, paquete `mobile_scanner`). Lee el QR del correo o de la
página del inscrito (la URL `/e/:slug/r/:código`; el backend toma el código del
final) y marca la llegada / entrega de kit. En escritorio sigue el campo de
texto (teclado o lector QR USB).

### Probar en un Android real (hecho, dic. 2026)

```bash
cd app_pasos
flutter run --release --dart-define=BACKEND_URL=https://app-pasos-za8s.onrender.com/api
```

1. **"Llegué"**: crea una salida que empiece en 10 min con el punto de
   encuentro donde estás; di "Voy"; abre la salida y toca **Llegué**. Acepta el
   permiso de ubicación. Debe marcar ✅ (a ≤ 300 m y desde 1 h antes). Prueba
   también lejos del punto: debe decir a qué distancia estás.
2. **Recordatorios**: con una salida en 1 h 5 min a la que vas, cierra la app y
   espera el aviso "⏰ En 1 hora" (Android puede retrasarlo unos minutos:
   son inexactos para no pedir el permiso de alarmas exactas). Ajustes →
   Notificaciones debe mostrar el canal "Salidas del club".
3. **QR**: inscríbete en un evento de prueba desde otro celular o la web,
   abre la gestión del evento → **Escanear QR con la cámara** → apunta al QR
   de la página de la inscripción. Debe aparecer "✓ Nombre · categoría · #dorsal".

Tests: `backend/tests/eventResults.test.js`, `backend/tests/eventEmails.test.js`,
`app_pasos/test/outing_reminders_test.dart`.

## Coach 2 (Sprint 7)

### Detalle del atleta

En el Panel del coach, tocar un atleta abre su detalle
(`lib/screens/panel/coach_athlete_screen.dart`):

- Sesiones de las últimas 3 semanas y las próximas 2, con su estado (hecha,
  sin hacer, hoy, próxima o **antes de empezar**: lo anterior al día en que
  empezó a seguir el plan no cuenta como fallado, igual que el cumplimiento).
- **De dónde salió cada "hecha"**: carrera grabada en la app, `.gpx`,
  Strava o marcada a mano (con km y duración). Al abrir el detalle se pone al
  día su bitácora: carreras de la app y, si tiene Strava conectado y pasaron
  6 h, sus actividades de Strava (con su propia conexión; si Strava falla,
  se muestra lo que había). También los entrenos fuera del plan.
- Carga, cumplimiento, riesgo y última carrera (lo que antes era la hoja).

### Comentarios por sesión

El coach toca una sesión y escribe ("Buen ritmo, el jueves más suave"); el
atleta lo ve en su plan (tarjeta **Tu coach** con el número sin leer y 💬 en
cada sesión) y responde. En el panel, el atleta con mensajes nuevos lleva
"💬 n". Se guardan por día (`SessionComment`), así que sobreviven a cuando el
coach actualiza el plan. Máx. 500 caracteres; el coach puede borrar los suyos.

### Ritmos por atleta

Suave/fondo (rango), umbral/tempo, series y ritmo de carrera, en min:seg por
km. El coach los escribe o usa los **sugeridos**: VDOT de Daniels con su
mejor carrera de ≥ 3 km de los últimos 90 días. El atleta ve en cada sesión
el ritmo que le toca según el tipo (suave/fondo/recuperación → suave;
tempo/calidad → umbral; series → series; carrera → ritmo de carrera).

### Plantillas de plan

Menú del grupo → **Guardar como plantilla**: guarda el plan con días
relativos (es del coach, sirve en cualquier club). **Usar una plantilla**:
eliges la plantilla y la fecha de la carrera, ves la vista previa (cuántas
sesiones quedan en el pasado, si reemplaza el plan actual y a cuántos atletas
se actualiza) y se aplica igual que subir un plan (los atletas conservan lo
ya hecho). Máx. 50 plantillas por coach.

### Reporte del grupo

Menú del grupo → **Reporte PDF** o **Reporte Excel (CSV)**: por atleta,
cumplimiento total y de 14 días, km de la semana vs plan, km de 28 días,
ritmo medio, riesgo (ACWR), última carrera, ritmos y avisos. El CSV lo arma el
backend (UTF-8 con BOM para que Excel respete las tildes); el PDF lo arma la
app con el paquete `pdf` (A4 horizontal). En web se descargan; en el celular
se comparten.

| Endpoint | Qué hace |
|---|---|
| `GET /api/clubs/:id/groups/:gid/athletes/:uid?tz` | Detalle (pone al día la bitácora; marca leídos los comentarios del atleta) |
| `POST …/athletes/:uid/comments` `{date, text}` · `DELETE …/comments/:cid` | Comentar / borrar mi comentario |
| `PUT …/athletes/:uid/paces` `{easyFrom, easyTo, threshold, interval, marathon, note}` o `{suggested: true}` · `DELETE` | Ritmos del atleta |
| `POST …/groups/:gid/plan/template` `{name, overwrite?}` | Guardar el plan del grupo como plantilla |
| `POST …/groups/:gid/plan/from-template` `{templateId, raceDate, preview?}` | Usar una plantilla |
| `GET /api/clubs/plan-templates` · `DELETE /api/clubs/plan-templates/:tid` | Mis plantillas |
| `GET …/groups/:gid/report.csv?tz` | Datos del reporte + CSV |
| `GET /api/plan` | Ahora trae `coach` (grupo, mis ritmos, sin leer, días con comentarios) y `pace` por sesión |
| `GET/POST /api/plan/comments` | El atleta lee (marca leídos) y responde |

Modelos nuevos: `SessionComment`, `PlanTemplate`; `TrainingGroup.paces`.
Lógica pura en `backend/utils/coachTools.js`; la sincronización con la app y
Strava se movió a `backend/services/planSync.js` (la usan la bitácora y el
panel). Tests: `backend/tests/coachTools.test.js`,
`app_pasos/test/coach_tools_test.dart`.

## Solicitudes de cambio y nutrición del atleta

### Solicitudes de cambio (5 al mes)

El atleta que sigue el plan de un grupo toca ⇄ en una sesión de hoy en
adelante (sin hacer) y le pide a su coach cambiarla: motivo obligatorio y,
si quiere, qué preferiría hacer. Tiene **5 cambios por mes calendario** (hora
local): cuentan las pendientes y las aprobadas; las rechazadas y las que
retira no. Una sola pendiente por día. La tarjeta **Tu coach** muestra
"Cambios pedidos este mes: n/5".

El coach las ve en el detalle del atleta (sección **Solicitudes de cambio**;
en el panel, el atleta lleva "⇄ n") y responde **Aprobar** o **No aprobar**
con un mensaje opcional. Al aprobar puede reescribir la sesión de ese día
(tipo, título, km, descripción, rutina de gimnasio) **solo para ese atleta**:
queda `custom` y `mergeGroupPlan` ya no la pisa cuando se actualiza el plan
del grupo. La respuesta le llega al atleta como comentario del coach en ese
día (cuenta como sin leer).

| Endpoint | Qué hace |
|---|---|
| `GET /api/plan` | `coach.changes`: `{limit, used, left, month, days: {fecha: {_id, status, reply}}}` |
| `GET /api/plan/change-requests?tz` | Mi cupo y mis últimas 30 solicitudes |
| `POST /api/plan/change-requests` `{date, reason, wanted?, tzOffsetMin?}` | Pedir el cambio (409 `CHANGE_LIMIT` / `PENDING`) |
| `DELETE /api/plan/change-requests/:rid` | Retirar una pendiente (devuelve el cambio) |
| `PATCH /api/clubs/:id/groups/:gid/athletes/:uid/change-requests/:rid` `{status: approved\|rejected, reply?, session?}` | El coach responde (y cambia la sesión) |
| `GET …/athletes/:uid` | Ahora trae `changeRequests`, `changeQuota` y `nutrition`; `GET …/athletes` trae `requests` (pendientes) por atleta |

Modelo `ChangeRequest`; lógica pura en `backend/utils/changeRequests.js`;
test `backend/tests/changeRequests.test.js`. App: `plan_screen.dart` (atleta)
y `lib/screens/panel/coach_athlete_extras.dart` (coach).

### Nutrición planificada por el coach

En el detalle del atleta, tarjeta **🥗 Nutrición** → *Planificar*: el coach
copia el prompt de nutrición (el mismo de la importación), lo pasa a su IA y
pega la respuesta. Se guarda como plan de comidas del atleta
(`NutritionPlan.source: 'coach'`, con `coach` y `group`) y el atleta lo ve en
su pantalla de Nutrición por tipo de día, con "Plan de comidas de tu coach".
Si el atleta ya tenía uno propio se pide confirmar el reemplazo (409
`HAS_OWN` → `replace: true`). El coach solo ve el contenido de los planes
hechos por un coach, no el plan propio del atleta ni lo que registra que
come. Si el atleta importa o edita su plan, vuelve a ser suyo.

| Endpoint | Qué hace |
|---|---|
| `PUT …/athletes/:uid/nutrition` `{text}` o `{days, gel, notes}` + `preview?`, `replace?` | Guardar el plan de comidas del atleta |
| `DELETE …/athletes/:uid/nutrition` | Quitar el plan hecho por el coach |

## Constancia de pago (PDF)

Para quien cobra sin RUC. Panel del coach → menú del grupo → *Constancia de
pago*, o el ícono de recibo en el detalle de un atleta (su nombre ya viene
puesto). `lib/screens/panel/payment_receipt.dart` arma un PDF A5 con quién
recibe, quién paga, concepto, periodo, monto en soles, medio de pago y
correlativo `C-AAAA-NNNN`, y lo comparte o descarga. Todo ocurre en el
dispositivo: no hay ruta ni modelo en el backend, y el correlativo y los datos
de quien cobra se recuerdan en SharedPreferences (por dispositivo).

No es boleta ni factura: el PDF lleva la leyenda `receiptLegalNote` ("no es un
comprobante de pago autorizado por SUNAT"). No quitarla. Test:
`test/payment_receipt_test.dart`.

## Publicar la versión web (PWA)

### En el mismo servicio de Render que el backend (así está publicada)

El backend sirve la app web en la raíz (`https://<backend>/`) si existe
`backend/public/app/index.html`. Esa carpeta **no está en git** (pesa ~46 MB):
se compila en el deploy con `backend/scripts/build-web.sh`, que descarga
Flutter 3.50.3, compila contra `PUBLIC_BASE_URL/api` (o la URL de Render) y
copia el resultado sin mapas de depuración. La API (`/api`), el visor en vivo
(`/track/…`), las páginas de eventos (`/e/…`) y Socket.IO siguen igual; el
resto de rutas GET devuelven la app. `index.html` y el service worker van sin
caché para que cada deploy se vea al instante.

En Render → el servicio → *Settings* → **Build Command**:

```bash
npm install && npm run build:web
```

⚠️ Compilar la web usa ~4 GB de RAM (medido) y ~1–2 min. Si el build de
Render no tiene esa memoria, el script avisa en el log
(`[build-web] AVISO: …`) y el backend se publica igual, sin la web. En ese
caso conviene compilar en GitHub Actions y entregarle el resultado a Render.

### Compilar a mano (cualquier hosting estático)

```bash
cd app_pasos
flutter build web --release --dart-define=BACKEND_URL=https://app-pasos-za8s.onrender.com/api
# Resultado en build/web → Firebase Hosting, Netlify o Vercel.
```

- Si la web queda en otro dominio, agrégalo a `CORS_ORIGINS` del backend en
  Render (si `CORS_ORIGINS` está vacío, el backend acepta cualquier origen).
  Servida desde el mismo backend no hace falta.
- `web/manifest.json` e `index.html` ya tienen nombre, colores (`#0B0B0C`),
  idioma y los íconos generados del logo (`web/icons/`, `favicon.png`).
- La instalación como app pide HTTPS (Render lo da).

## Hoja de ruta

| Fase | Contenido | Estado |
|---|---|---|
| 0 | Layout de escritorio, PWA, Panel de clubes, roles de club | ✅ |
| 1 | Salidas recurrentes (martes/jueves 6am), punto de encuentro en mapa, ruta GPX, grupos por ritmo, cupo, check-in de asistencia, historial de asistencia | ✅ |
| 2 | Eventos con inscripción: formulario configurable, link público sin app, comprobante Yape/Plin, inscritos exportables, dorsales, check-in por código/QR | ✅ |
| 3 | Tracking avanzado en escritorio: mapa multi-corredor en vivo, comparar carreras (fantasma), dashboard del club | ✅ (falta: mapa en vivo de un evento con dorsales, comparar con carreras de Strava/GPX) |
| 4 | Panel del coach: grupos, plan por grupo sincronizado, carga y cumplimiento por atleta; importación unificada con prompt para la IA (plan + gym + correr) | ✅ |
| 5 | Nutrición y peso | ✅ (S8 peso y medidas, S9 nutrición) |
| 6 | Web pública: home (qué es, cómo funciona, planes: gratis para atletas, de pago para coaches), registro e inicio de sesión desde la web, cobro a coaches | Pendiente (al final) |

### Sprints (2 semanas cada uno)

| Sprint | Objetivo | Entregables | Estado |
|---|---|---|---|
| S1 | Fase 0 | Escritorio, PWA, panel de clubes, roles | ✅ |
| S2 | Fase 1 | Salidas recurrentes, punto de encuentro, asistencia | ✅ |
| S3 | Fase 2 | Eventos con inscripción pública, Yape/Plin, dorsales, check-in | ✅ |
| S4 | Fase 3 | Mapa en vivo del club, dashboard, comparar carreras | ✅ |
| S5 | Fase 4 | Importación con IA, grupos, plan del grupo, panel del coach | ✅ |
| S6 | Cerrar pendientes 1–3 | Recordatorio push antes de la salida, lector QR con cámara, resultados/tiempos del evento, correo de confirmación, prueba de "Llegué" en Android | ✅ (probado en un Android real) |
| S7 | Coach 2 | Comentarios del coach por sesión, plantillas de plan reutilizables, ritmos por atleta, reporte del grupo (PDF/Excel), marcar sesiones con Strava/GPX de la bitácora | ✅ |
| S8 | Fase 5 (a) | Registro de peso y medidas, tendencia, objetivo; vista para el coach (opt-in) — ver `docs/BODY.md` | ✅ |
| S9 | Fase 5 (b) | Nutrición: comidas/hidratación por día, plan de carrera (carga de carbohidratos, geles), con el mismo flujo del prompt — ver `docs/NUTRITION.md` | ✅ |
| S10 | Fase 6 (a) | Home pública: qué es, cómo funciona (atletas, coaches, clubes), planes y precios, preguntas frecuentes, política de privacidad; **dos entradas directas**: "Soy atleta" y "Soy coach" (ver abajo) — ver `docs/PUBLIC_WEB.md` | ✅ (falta completar la política de privacidad y publicar) |
| S11 | Fase 6 (b) | Plan de pago para coaches: pasarela (Culqi / Mercado Pago / Stripe, por decidir), límites por plan, prueba gratis | |
| S12 | Lanzamiento | Dominio, hosting web, SEO, analítica, onboarding de coaches | |

**Entrada a la app (decisión de Jessica, para S10):** nada de gestión de
roles avanzada al entrar. La home tiene dos botones, cada uno con su propio
login, que lleva directo a su sitio (sin un login común que después redirija):

- **Soy atleta** (gratis) → `/login` → la app del corredor (Inicio, Correr,
  Gimnasio, Coach, Clubes).
- **Soy coach** (de pago) → `/coach/login` → directo al Panel del coach (grupos,
  atletas, planes, eventos). Registrarse como coach marca la cuenta como coach
  y abre la prueba gratis / el pago (S11).

Por dentro es la misma cuenta y el mismo backend: un coach puede entrar
también por "Soy atleta" para correr con su cuenta. Los roles de club
(creador/organizador) se quedan, pero solo como un permiso dentro del club,
no como algo que se elige al entrar. Cambio de esquema previsto:
`User.accountType` (`athlete` | `coach`).

El cobro a coaches toca pagos y cuentas: antes de S11 hay que decidir la
pasarela, los precios y qué incluye cada plan.

Datos personales en inscripciones (DNI, contacto de emergencia): la página
pide consentimiento explícito (Ley 29733) y lo guarda (`consentAt`). Falta
publicar una política de privacidad completa del club/app.
