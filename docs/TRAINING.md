# Módulo Entrenamiento (resistencia)

Análisis profesional de carrera (y otros deportes de resistencia) con sesiones
importadas de Strava **a elección del usuario** o registradas a mano.

Entrada: Explorar → **Entrenamiento** (`TrainingHubScreen`).

## Flujo

1. **Conectar Strava** (reutiliza el OAuth de `/api/routes/strava/*`, scope `activity:read_all`).
2. **Elegir actividades** (`StravaImportScreen`): lista paginada de `GET /athlete/activities`;
   las ya importadas aparecen marcadas. Máx. 15 por importación.
3. **Importar**: por cada actividad se pide el detalle (`GET /activities/:id`) → splits por km,
   vueltas, mejores esfuerzos, cadencia, `workout_type`, `perceived_exertion`. Se guarda en
   `TrainingSession` (upsert por `user + stravaActivityId`; reimportar no pisa RPE/notas/tipo).
4. **Analizar**: detalle de sesión con insights + el atleta anota tipo, RPE, sensación y notas.
5. **Progresar**: el hub muestra forma, nivel, objetivo y plan de la próxima semana.

Independiente de `Route` (portadas/mapas): una actividad puede estar en ambos.

## Motor (`backend/services/trainingAnalysisService.js`, funciones puras)

| Concepto | Cálculo |
|---|---|
| FC máx | Perfil → si no, la mayor `maxHeartRate` observada (≥150) → si no, sin zonas |
| Zonas | % FC máx: Z1 <60, Z2 60–70, Z3 70–80, Z4 80–90, Z5 ≥90 (por split si hay FC por km) |
| Carga | TRIMP Banister `min × HRR × 0.64 × e^(1.92·HRR)`; sin FC: `RPE × min × 0.4` (misma escala); sin nada: `min × factor deporte` |
| Splits | CV de ritmo, 1ª vs 2ª mitad (negativo < −2 %, positivo > +3 %), desacople Pa:HR |
| Tipo auto | `workout_type` 1 → carrera; vueltas/splits con CV > 12 % → series; ≥ 80 min o ≥ 16 km → larga; FC ≥ 84 % o RPE ≥ 7 → tempo; FC < 68 % → suave/recuperación |
| Comparación | Última sesión del mismo deporte y tipo con distancia ±25 %: Δ ritmo y Δ FC |
| CTL / ATL / TSB | EWMA 42 d / 7 d de la carga diaria (días en hora de Lima); TSB = CTL − ATL |
| ACWR | carga 7 d ÷ (carga 28 d / 4): <0.8 baja, 0.8–1.3 óptima, 1.3–1.5 precaución, >1.5 riesgo |
| VDOT | Daniels sobre la mejor actividad ≥ 3 km o mejor esfuerzo ≥ 3 km de los últimos 90 días (cota inferior) |
| Predicciones / ritmos | Bisección sobre la fórmula de Daniels; E 62–70 %, M 81 %, T 88 %, I 98 %, R 105 % del VDOT |
| Eficiencia | (m/min) / FC en rodajes; últimas 3 semanas vs 3–9 semanas atrás |
| Objetivo | VDOT requerido para la marca; VDOT/semana necesario: ≤0.3 alcanzable, ≤0.6 ambicioso; fase base/construcción/específica/taper |

### Recomendación semanal (`weeklyRecommendation`)

Base = km de la semana pasada (o media de 4). Orden de reglas:
`start` (sin datos → 15 km) · `taper` (≤ 2 semanas a la carrera: ×0.7, última ×0.5) ·
`reduce` (ACWR > 1.5 o TSB < −30: ×0.75) · `hold` (ACWR 1.3–1.5 o TSB < −20) ·
`deload` (3 semanas seguidas subiendo: ×0.75) · `rebuild` (carga baja) · `build` (×1.08).
Plan 80/20: 1 tirada larga (30 %), 1–2 sesiones de calidad (tempo, series) según días/semana,
resto suaves; con ritmos VDOT si hay nivel, si no por RPE.

## API `/api/training`

| Método | Ruta | Descripción |
|---|---|---|
| GET/PUT | `/profile` | FC máx/reposo, `weeklySessions` (2–7), `goal {name, distanceKm, targetTimeSec, date}` |
| GET | `/summary` | `summary` (weeks, load, fitness, intensity, efficiency, goal, recommendation) + `hasStrava` |
| GET | `/sessions?limit&before` | Lista con análisis ligero (tipo, carga, ritmo) |
| GET | `/sessions/:id` | Sesión completa + `analysis` (insights, zonas, splits, comparison) |
| POST | `/sessions` | Registro manual (`movingTime` s obligatorio, `distance` m) |
| PUT | `/sessions/:id` | `sessionType`, `rpe`, `feeling`, `notes`, `title` |
| DELETE | `/sessions/:id` | Borra solo del módulo (no de Strava) |
| GET | `/strava/activities?page` | Actividades de Strava con `imported`/`sessionId` |
| POST | `/strava/import {activityIds}` | Importa ≤ 15; secuencial; corta al primer 429 y devuelve `failed` |
| POST | `/sessions/gpx` | Sube un `.gpx` (texto, ≤ 15 MB) o un `.fit` / `.zip` de Garmin Connect (base64): `{gpx \| fit, sport?, title?, sessionType?, rpe?, feeling?, notes?, runWorkoutId?, tzOffsetMin?}` → 201 `{session, stats, plan:{added, marked}}`; 409 `GPX_DUPLICATE` + `sessionId` si ya se subió |

`POST /sessions` y `PUT /sessions/:id` aceptan también `runWorkoutId` (ligar a una rutina de
correr; `null` la desliga). Si la sesión no trae tipo/título, toma los de la rutina.

## Subir .gpx (`backend/services/gpxActivity.js`, puro)

`gpxToSession(xml)` lee los `trkpt` (lat/lon/ele/time + FC y cadencia de las extensiones
Garmin/Coros/Strava) y calcula:

- **Distancia y tiempo en movimiento**: tramos a ≥ 0,5 m/s y con huecos ≤ 120 s; las pausas
  se descuentan (`stats.pausedSec`) y los saltos de GPS (> 50 m/s) se ignoran.
- **Parciales por km** (y el último parcial si pasa de 100 m), **mejores marcas** (400 m, 1K,
  milla, 5K, 10K, 15K, media, maratón) con ventana deslizante interpolada.
- **Desnivel +** suavizado con histéresis de 2 m; **FC** media/máx; **cadencia** (en carrera se
  duplica si viene por pierna).
- Huella `gpxHash` (sha1 de inicio, distancia y puntos): índice único por usuario → no se
  duplica.

Errores claros: sin `trkpt`, ruta planificada sin tiempos, menos de 50 m. Si hay plan activo
(`TrainingPlan`) se agrega a su bitácora (`source: 'gpx'`) y se marca la sesión del día.

## Subir .fit (`backend/services/fitActivity.js`, puro)

El formato nativo de Garmin, Coros, Suunto, Wahoo y Polar. Mientras el programa de API de
Garmin no acepte solicitudes nuevas (pausado desde 09/2026), es la vía para traer actividades
del reloj: Garmin Connect web → actividad → ⚙ → **Exportar original** (baja un `.zip` con el
`.fit`; se acepta tal cual, guardado o deflate).

- Lector propio del protocolo FIT, sin dependencias: definiciones (little/big-endian, campos
  de desarrollador saltados), cabecera de hora comprimida y FIT encadenados. Lee `file_id`
  (rechaza cursos, `type 6`), `session`/`sport` (running, trail por `sub_sport 3`, bici,
  caminata, senderismo) y `record` (posición en semicírculos, `enhanced_altitude`, FC,
  cadencia, distancia del reloj).
- `fitToSession(buffer)` → mismo cálculo que el .gpx (`pointsToSession`). Si todos los puntos
  traen la distancia del reloj, se usa esa (sirve también en cinta, sin GPS); si no, el GPS.
- Se guarda con `source: 'gpx'` (= subida de archivo) y la misma huella `gpxHash`.
- App: `pickActivityFile` (`lib/utils/gpx_picker.dart`) reconoce .gpx / .fit / .zip por el
  contenido; .fit ≤ 10 MB. En la bitácora del plan, el .fit va por `POST /training/sessions/gpx`.

## Rutinas de correr, trail, bici y natación `/api/run-workouts`

Plantillas como «Series 6×800», «Rodada 1 h Z2» o «Nado 8×100» (`models/RunWorkout.js`): `name` (único por
usuario), `sport` (`run|trail|ride|swim`, por defecto `run`; las rutinas viejas sin deporte cuentan como
`run`), `poolLengthM` (25/50, solo natación), `type` (`easy|long|tempo|intervals|fartlek|hills|recovery|race|technique|other`),
`steps[{kind: warmup|run|interval|cooldown|drill, repeat, distanceKm|durationMin, target,
restDistanceKm|restDurationMin, restTarget, note, elevationGainM, stroke, equipment, sendOffSec}]`, `notes`.

Campos por deporte (el servidor descarta los que no tocan):

| Deporte | Objetivo (`target`) | Extra |
|---|---|---|
| `run` | ritmo min/km («4:30»), zona o texto | — |
| `trail` | igual; sin objetivo estima con suave × 1,25 | `elevationGainM` (D+ del paso; cada 100 m suma el tiempo de 1 km) |
| `ride` | velocidad («28 km/h»), zona o vatios; sin velocidad estima 25 km/h | `elevationGainM` |
| `swim` | ritmo por 100 m («1:45»); sin ritmo estima 2:00/100 m | `stroke` (`free|back|breast|fly|im|kick|choice`), `equipment` (`pull|board|fins|paddles|snorkel`), `sendOffSec` («sales cada», solo series: fija el tiempo de cada repetición con el descanso incluido); `kind: drill` = técnica |

| Método | Ruta | Descripción |
|---|---|---|
| GET | `/` | Lista (`?sport=` filtra) con `summary` («15 min calentamiento @ suave · 6 × 800 m @ 4:30 (rec 2 min trote)…»; al nadar «8 × 100 m libre con pull @ 1:45 (cada 2:00)»), `estimate {km, min}` (ritmo suave del perfil de corredor), `timesDone`, `lastDone` |
| POST | `/` | Crea (409 si el nombre existe) |
| GET | `/:id` | Rutina + `history[{date, km, paceMinKm, avgHr, rpe, feeling, source}]` + `trend {text, paceDeltaSec, hrDelta}` (primera mitad vs última; necesita ≥ 2 registros con ritmo). En bici la tendencia va en km/h y al nadar en s/100 m |
| PUT/DELETE | `/:id` | Editar / borrar (las sesiones quedan, solo se desligan) |

Una sesión manual ligada a una rutina toma su deporte si no manda `sport`. La importación unificada
(`/api/import`, `runs`) acepta `sport`/`deporte`, `m` (metros), `gain`, `stroke`/`estilo`, `equipment`, `sendOff` y `poolM`.

Lógica pura en `services/runWorkouts.js` (`sanitizeWorkout`, `summarize`, `estimate`,
`workoutProgress`); el mismo resumen/estimación en Dart: `lib/utils/run_workout_format.dart`.

Token de Strava: `services/stravaClient.js` (`getStravaAccessToken` refresca y persiste cifrado;
compartido con `/api/routes/strava/sync`).

## Flutter

- `lib/models/training.dart`, `lib/services/training_service.dart`, `lib/providers/training_provider.dart`
- `lib/screens/training/`: `training_hub_screen.dart`, `strava_import_screen.dart`,
  `training_session_screen.dart`, `training_log_screen.dart`, `training_profile_sheet.dart`, `training_widgets.dart`
- «Registrar» abre: **Subir .gpx o .fit** (`gpx_upload_screen.dart`: deporte, rutina, RPE, sensación →
  resumen y «Ver análisis completo»), **A mano** y **Mis rutinas: correr, bici, nado**
  (`run_workouts_screen.dart`: lista con filtro por deporte; editor con selector Correr/Trail/Bici/Natación,
  plantillas de cada deporte, piscina 25/50 m y, por paso, D+ (trail/bici) o estilo, material y «sales cada»
  (natación, distancias en metros); detalle con tendencia, gráfico de ritmo —velocidad en bici, /100 m al
  nadar— e historial; registrar con .gpx o a mano con el deporte ya elegido).

## Tests

`cd backend && npm test` → `tests/trainingAnalysisService.test.js` (VDOT, ritmos, carga, splits,
clasificación, comparación, semanas, build/reduce/deload, objetivo) y
`tests/gymRunImport.test.js` (GPX sintético con pausa, cuesta y FC; errores; rutinas de correr) y
`tests/fitActivity.test.js` (FIT sintético: GPS, cinta, trail/bici, hora comprimida, .zip, errores).
Flutter: `test/run_workout_format_test.dart`.

## Pendiente / ideas

- Importar también las carreras del Tracking en vivo como `TrainingSession`.
- Webhook de Strava para avisar de actividades nuevas (sigue siendo opcional importarlas).
- Pasar el resumen al Coach IA como contexto RAG.
