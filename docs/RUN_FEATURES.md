# Funciones de carrera (seguridad, récords, plan, social, clima, progreso)

Paquete de 16 funciones sobre el tracking. Todo el texto de la app es en español; las fechas de calendario se manejan como `YYYY-MM-DD` local con `tzOffsetMin` (Lima = -300).

## Mapa rápido

| # | Función | App (Flutter) | Backend |
|---|---|---|---|
| 1 | SOS + alertas automáticas | `screens/tracking/runner_safety_controls.dart`, `services/safety_monitor.dart`, `utils/safety.dart`, `screens/run_features/safety_screen.dart` | `routes/safety.js`, `utils/safety.js` |
| 2 | Récords personales automáticos | `screens/run_features/record_celebration.dart`, `services/medal_image.dart` | `utils/bestEfforts.js`, `models/RunRecord.js`, `services/runPostProcess.js` |
| 3 | Plan de carrera | `screens/run_features/plan_screen.dart`, `widgets/today_plan_card.dart` | `services/planGenerator.js`, `models/TrainingPlan.js`, `routes/plan.js` |
| 4 | Video 3D para Reels/TikTok | opción en `route_3d_screen.dart` → abre `/track/CODE#video` | `public/track.html` (`recordVideo`) |
| 5 | Clubes | `screens/run_features/clubs_screen.dart` | `models/Club.js`, `routes/clubs.js`, `utils/clubStats.js` |
| 6 | Segmentos | `screens/run_features/segments_screen.dart`, botón "Crear segmento" en `RunDetailScreen` | `utils/segments.js`, `models/Segment.js`, `models/SegmentEffort.js`, `routes/segments.js` |
| 7 | Feed de amigos con reacciones | `screens/run_features/feed_screen.dart` | `routes/runs.js` (`feed`, `react`), `utils/friends.js` |
| 8 | Retos solidarios | causa del club (en `clubs_screen.dart`) | `Club.cause`, `utils/clubStats.js` (`causeActive`) |
| 9 | Clima, UV y aire | `widgets/weather_card.dart`, `services/weather_service.dart`, `utils/weather_advice.dart` | — (Open-Meteo directo) |
| 10 | Pasos automáticos | `widgets/auto_steps_card.dart`, `services/pedometer_service.dart`, `utils/step_counter_math.dart` | `/api/steps` existente |
| 11 | Kilometraje de zapatillas | `screens/run_features/shoes_screen.dart` | `models/Shoe.js`, `routes/shoes.js` |
| 12 | Pendientes de subir | `screens/run_features/pending_uploads_screen.dart`, `widgets/pending_uploads_banner.dart` | — |
| 13 | Dashboard de progreso | `screens/run_features/progress_dashboard_screen.dart` | `utils/runStats.js`, `GET /api/runs/stats` |
| 14 | Riesgo de lesión | tarjeta en el dashboard + intención del Coach | `assessInjuryRisk` en `utils/runStats.js` |
| 15 | Exportación al data lake | — | `scripts/export-datalake.js`, `utils/anonymize.js` (ver `docs/DATA_LAKE.md`) |
| 16 | Coach de voz | botón 🎙️ en `runner_safety_controls.dart`, `services/voice_coach_service.dart`, `utils/voice_coach.dart` | — |

Las pantallas se abren desde **Explorar**: Plan de carrera, Mi progreso, Amigos, Clubes, Segmentos, Zapatillas y Seguridad SOS. El clima y los pendientes están en el hub de Tracking, y los pasos automáticos en Pasos. Las llamadas usan `RunFeaturesApi.instance` (JSON y token de `FlutterSecureStorage`). La UI común (`LoadBuilder`, `RfCard`, `RfEmpty`) está en `rf_common.dart`.

## Post-proceso al cerrar una carrera

`finalizeSession` llama a `runPostProcess(session)`. Es best-effort (un fallo no rompe el cierre) e idempotente (se puede reprocesar). Pasos:

1. **Récords**: `computeBestEfforts` saca el mejor tiempo en 1K, 5K, 10K, 21K y 42K con una ventana deslizante interpolada sobre el track acumulado. Descarta puntos con precisión > 50 m y saltos > 12 m/s. Se compara con `RunRecord`: si el récord ya proviene de esta misma carrera, no cuenta como nuevo.
2. **Segmentos**: busca los candidatos por bbox y los evalúa con `matchSegment`. Requisitos: pasar por todos los checkpoints (cada 50 m) en orden, a ≤ 35 m, con una distancia recorrida de ±25 % del segmento. Hace upsert en `SegmentEffort` y devuelve el puesto y si es tu mejor marca (PR).
3. **Zapatilla**: si la sesión tiene `shoe`, suma el delta respecto a `shoeKmApplied`. El estado es `ok`, `warn` (desde `warnKm`, 600 por defecto) o `replace` (desde `limitKm`, 800).
4. **Plan**: `markRunInPlan` marca la sesión del día si recorriste ≥ 60 % de la distancia planificada.

El resultado se guarda en `session.achievements` y se devuelve en `POST /api/tracking/:code/close` como `newRecords`, `segments`, `shoe` y `plan`. Si hay récords, la app muestra confeti, lo anuncia por voz y ofrece la medalla (PNG de 1080×1350) para compartir o guardar. El resumen añade líneas sobre segmentos, plan y zapatilla.

## Endpoints

| Ruta | Métodos |
|---|---|
| `/api/runs` | `GET records`, `GET stats?tz&weeks`, `GET feed` (amigos, 21 días), `POST /:code/react {type}` (alterna la reacción; solo amigos; si la carrera está en vivo emite `feedReaction`) |
| `/api/shoes` | `GET`, `POST`, `PUT /:id`, `DELETE /:id`. La vista incluye `status` y `percent`. `POST /api/tracking/create` acepta `shoeId` |
| `/api/segments` | `GET ?lat&lng&radiusKm` (cercanos, máx. 50 km) o sin coordenadas (los que creaste o corriste); `POST {name, points}` (200 m–50 km; detecta tus últimas 20 carreras); `GET /:id` (leaderboard + `myHistory`); `DELETE /:id` (solo el creador) |
| `/api/plan` | `GET ?tz` (plan activo, `today`, progreso); `POST {goalKm, raceDate, daysPerWeek, raceName, tzOffsetMin, preview}`; `POST /import {text, raceDate?, raceName?, goalKm?, tzOffsetMin?, preview?}` (pega tu hoja de plan; ver `docs/RUNNING_COACH.md`); `PATCH /sessions/:sid {done}`; `DELETE`. **Bitácora**: `GET /journal?tz` (además suma sola las carreras de la app del periodo y quita las eliminadas); `POST /log {date, km, durationSec?, name?, source: 'gpx'\|'manual', externalId?}` (409 si el `externalId` ya está); `DELETE /log/:id` (las de la app se quitan desde Mis carreras); `POST /strava-sync` (409 `STRAVA_NOT_CONNECTED` si falta conectar) |
| `/api/clubs` | `GET` (mis clubes); `POST`; `POST join {code}`; `GET /:id` (progreso del mes, ranking, causa, miembros en vivo, salidas); `PUT /:id` (solo el dueño: meta y causa; `cause: null` la quita); `POST /:id/leave`; `POST /:id/outings`; `POST /:id/outings/:oid/rsvp` |
| `/api/safety` | `GET`/`PUT contacts` (máx. 3; un celular peruano de 9 dígitos recibe el prefijo 51); `POST sos {roomCode, latitude, longitude, reason}`; `POST sos/resolve` |

### Eventos Socket.IO nuevos

- `sosAlert {reason, runnerName, latitude, longitude, mapsUrl, at}`: banner rojo para los espectadores (app y `track.html`) con un botón al mapa.
- `sosResolved`: quita el banner.
- `feedReaction {type, name}`: el corredor en vivo la escucha por TTS.

## Detalles por función

**SOS (1)**: el botón SOS abre una hoja con un botón de WhatsApp por cada contacto (`wa.me` con un mensaje que incluye la ubicación y el enlace en vivo), y además avisa al servidor. La alerta automática (`SafetyMonitor`) se activa en Seguridad SOS en dos casos:

- **Caída**: caída libre (< 0,6 g), un impacto (> 2,7 g) en menos de 1 s y luego ~3 s casi quieto (`FallDetector`).
- **Inactividad**: N minutos sin moverse durante una carrera (`InactivityMonitor`).

En ambos casos aparece "¿Estás bien?" con una cuenta de 30 s. Si nadie responde, avisa al servidor y abre WhatsApp con el primer contacto. WhatsApp exige que la persona toque "Enviar": una app no puede mandar mensajes sola.

**Plan (3)**: `generatePlan` arma entre 2 y 24 semanas con fases base, construcción, descarga (cada 4.ª semana), taper y carrera. La tirada larga es el domingo y la calidad el jueves. El pico depende del objetivo (5/10/21,1/42,2 km). La tarjeta "Hoy toca" se muestra en Explorar y el Coach responde "¿qué me toca hoy?". Los recordatorios funcionan **solo dentro de la app**: no hay push.

**Bitácora de entrenamiento** (`plan_journal_screen.dart`, `services/planJournal.js`; se abre desde la tarjeta 📓 del plan). Muestra:

- la meta: nombre, distancia y fecha;
- **cuántas semanas y días faltan**, y en qué semana del plan vas;
- dos barras de avance: tiempo del plan y km hechos sobre los planificados;
- el estado: adelantada (≥ 105 % de lo previsto a hoy), al día (≥ 85 %) o atrasada;
- tu carrera más larga frente al fondo objetivo, y tu ritmo medio;
- un gráfico de km acumulados (plan vs. hecho) y las semanas con su barra;
- la lista de entrenos.

Fuentes de los entrenos:

- **App**: se suman solos al cerrar la carrera (`runPostProcess`).
- **.gpx**: `lib/utils/gpx_activity.dart` saca la fecha local, los km y la duración de los `<time>` del archivo; si no trae horas, pide la fecha. El id `gpx:<inicio>` evita subir el mismo archivo dos veces.
- **Strava**: `POST /plan/strava-sync` trae las carreras (`Run`, `TrailRun`, `VirtualRun`) desde el inicio del plan. Al abrir la bitácora se sincroniza solo si pasaron más de 6 h.
- **Manual**.

Cada entreno de ese día marca la sesión del plan si cubre ≥ 60 % de su distancia. Al quitarlo, la sesión se desmarca, salvo que otro entreno del mismo día la siga cubriendo.

**Video 3D (4)**: en el visor web, `MediaRecorder` graba un canvas de 720×1280 durante 11 s. La cámara va **detrás del corredor** (`chasePose`: 0,55 detrás, 0,45 de alto, rumbo suavizado) mientras se dibuja la ruta (78 % del video). Luego se aleja a la vista general y aparecen las métricas. No gira 360°. Usa mp4/H.264 si el navegador lo soporta y, si no, webm. El botón cambia a "📤 Compartir video" (Web Share o descarga). Desde la app se abre `/track/CODE#video`, que graba solo al cargar.

**Clubes y causas (5, 8)**: cada club tiene un código, una meta mensual de km y un ranking del mes por suma de km de sus carreras. La causa solidaria tiene meta de km, fechas y un compromiso (por ejemplo, "1 sol por km"). La app no cobra ni procesa dinero.

**Feed (7)**: muestra las carreras de los últimos 21 días de tus "amigos": miembros de tus clubes y rivales o creadores de tus retos. Las reacciones usan los mismos tipos que los power-ups, excepto voz.

**Clima (9)**: Open-Meteo (forecast + air-quality), sin API key. Las coordenadas se redondean a 2 decimales (~1 km) por privacidad, con caché de 30 min. `adviseBestHour` puntúa las próximas horas según temperatura, lluvia, viento, UV y AQI europeo, y recomienda la mejor.

**Pasos automáticos (10)**: el podómetro del sistema (`pedometer`) devuelve un contador acumulado desde el reinicio. `applyStepReading` lo convierte en pasos del día y gestiona los reinicios del teléfono y el cambio de fecha. Se activa en la tarjeta de Pasos y pide `ACTIVITY_RECOGNITION`.

**Pendientes de subir (12)**: lista las colas en disco de `LocationUploader` con su sala, número de puntos y antigüedad. Permite subir ahora o descartar.

**Progreso y riesgo (13, 14)**: `buildRunStats` calcula km semanales, la tendencia de ritmo (regresión), el ACWR, km por mes, hora y día de la semana, y tu hora favorita. `assessInjuryRisk` compara la carga de los últimos 7 días con el promedio semanal de los días 7–35:

| Resultado | Condición |
|---|---|
| alto | la carga sube > 30 % y además el ritmo va > 3 % más lento |
| moderado | solo la subida de carga, o un ACWR > 1,5 |
| desconocido | base < 3 km |

Es orientativo y no reemplaza a un profesional.

**Coach de voz (16)**: el botón 🎙️ escucha una frase (`speech_to_text`, es_PE) y la interpreta con `parseVoiceQuery`. Entiende preguntas sobre distancia, ritmo, tiempo, cuánto falta para la ruta, la hora y "¿cómo voy?". Responde por TTS con los datos de la carrera.

## Intenciones nuevas del Coach (sin IA)

- `planToday`: "¿qué me toca hoy?"
- `injuryRisk`: "¿tengo riesgo de lesión?"
- `myRecords`: "mis récords"

La base de conocimiento incluye documentos `app-*` para cada función.

## Tests

- **Backend**: `bestEfforts`, `segments`, `planGenerator`, `runStats`, `datalake`, `safetyClubs` y `knowledgeBase`.
- **App**: `test/run_features_utils_test.dart` y `test/run_features_widgets_test.dart`.

## Limitaciones conocidas

- Las rutas nuevas no tienen tests de integración con MongoDB; solo se probó la lógica pura.
- Los builds nativos de Android e iOS no se verificaron en este entorno. Hay que probar en un dispositivo los permisos de micrófono, reconocimiento de actividad y sensores.
- iOS: no hay `Podfile` en el repo. Al generarlo, agrega las macros de `permission_handler` (`PERMISSION_MICROPHONE`, `PERMISSION_SPEECH_RECOGNIZER`, `PERMISSION_SENSORS`) en `post_install`.
- No hay notificaciones push: los recordatorios del plan y las reacciones del feed se ven al abrir la app.
- El video se graba en el navegador (visor web), no de forma nativa.
