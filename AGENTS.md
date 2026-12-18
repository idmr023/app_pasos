# HybridPace

Flutter app + Node.js backend para competencias de pasos entre amigos + gimnasio con rutinas y temporizador.

**Marca:** el nombre visible es siempre **HybridPace** (app, web, correos, textos para compartir, álbum de galería, PDFs). "App Pasos" ya no se usa. ID de la app: `com.hybridpace.app` en Android (`applicationId`/`namespace`, Kotlin en `kotlin/com/hybridpace/app/`), iOS, macOS y Linux, en Asset Links (`backend/utils/assetLinks.js`) y como user agent de los mapas. Solo quedan como nombres internos (no visibles) la carpeta/paquete Dart `app_pasos` y los canales nativos `app_pasos/battery` y `app_pasos/raw_gps`.

## Estructura

```
app_pasos/       → Flutter app (Android, iOS, Web, Windows, Linux, macOS)
backend/         → Node.js/Express API + MongoDB
web_public/      → Web pública estática (inicio, privacidad, eliminar cuenta): Static Site de Render; la app web la sirve el backend (docs/PUBLIC_WEB.md)
docs/            → Documentación para el agente (DESIGN, ARCHITECTURE, NAVIGATION, GYM_MODULE, XP_LEVELS, THEME, GAME, LEAGUES, TRAINING, ROUTE_3D, COACH_RAG, LIVE_CHEERS, RUN_FEATURES, DATA_LAKE, PANEL, BODY, NUTRITION, SOCIAL_RUNS, PUBLIC_WEB, IMPLEMENTACIONES_FUTURAS = roadmap de producto)
```

## Navegación Principal

5 pestañas (`NavigationBar` + IndexedStack diferido; índices en `MainShell.tabHome/tabRun/tabGym/tabCoach/tabProfile`). **Diseño**: estilo duro y minimalista, ver `docs/DESIGN.md` (tokens en `AppTheme`, piezas en `lib/widgets/ui_kit.dart`, fuentes Inter Tight + JetBrains Mono empaquetadas; un solo acento, esquinas de 4 px, sin sombras ni degradados, sin `letterSpacing` ≥ 1).
- **Inicio** (tab 0) — HomeScreen: saludo, coach compañero, accesos directos (`HomeShortcuts`: Salir a correr · Social runs cerca · Crear portada · **Mi semana** = `WeekCalendarScreen`, calendario semanal con gimnasio, carreras y otros deportes, hechos y por hacer; también en Gimnasio), pasos de hoy, pasos automáticos, retos de pasos activos/finalizados, crear/unirse
- **Deportes** (tab 1, antes Correr) — LiveHubScreen: arriba selector **Correr / Trail / Bici / Natación** (se recuerda en SharedPreferences `sports_hub_sport`), pendientes, clima y plan de hoy (correr/trail); sección *Rutinas de <deporte>* (mis rutinas filtradas, calentamiento del deporte, subir .gpx/.fit, registrar a mano, todo con el deporte preseleccionado); *En vivo* (no en natación; en bici «salida en vivo», sin evento con dorsal), *Correr con otros* (**Social runs cerca de ti**, ver `docs/SOCIAL_RUNS.md`, y Clubes; solo correr/trail), *Entrenar* (Plan de carrera y Zapatillas solo correr/trail; Segmentos y SOS salvo natación) y *Mis carreras en vivo* (salvo natación). Tracking en vivo: carreras en vivo con Socket.IO (corredor comparte GPS en tiempo real, espectadores se unen con código de 6 chars, chat con reacciones + TTS). Km persistidos en backend (`finalizeSession` calcula totalDistance/avgSpeed/maxSpeed/avgPace al cerrar; cierre determinista vía `POST /tracking/:roomCode/close` con fallback al timer de 30s). Al salir, el corredor ve resumen con km/tiempo/ritmo + compartir. Sección "Mis carreras" en el hub (`GET /tracking/sessions`): tocar abre `RunDetailScreen` (mapa coloreado por ritmo de cada km, totales, parciales con km más rápido/lento, gráfico de ritmo y elevación, **ver en 3D**, crear portada, eliminar; cálculo en `lib/utils/run_analysis.dart` sobre `/history?full=true`, test `test/run_analysis_test.dart`); deslizar para eliminar (con "Deshacer") → papelera 15 días (`TrackingTrashScreen`: restaurar, borrar para siempre, vaciar). Espectador ve mapa OSM en vivo (flutter_map) con polyline del recorrido + banner si la sesión ya finalizó. **Nombre obligatorio para entrar** (app, link web y servidor; ver abajo). **Carreras finalizadas se pueden abrir** (`POST /tracking/join` responde `ended: true` en vez de 400): el espectador ve el recorrido completo, el chat, "Resumen" (`RunDetailScreen(readOnly: true)`) y "3D". **Vistas unificadas** (corredor, espectador y visor web): Mapa | Satélite | 3D | Seguir (`TrackingViewMode` + `TrackingViewSwitcher` + `TrackingViewport`; corredor en `RunnerMapViews`). **Vista 3D** (`Route3DScreen`, ver `docs/ROUTE_3D.md`): terreno real + satélite, ruta de un color (opción Ritmo/Pendiente), cámara de seguimiento cercana y estable (progreso por distancia, rumbo de una ventana larga, giro ≤ 0,8 rad/s; no gira 360°), vista por capas solo post-carrera, exportar historia 9:16 / sticker transparente, compartir o guardar en galería; desde Mis carreras, el resumen del corredor y el espectador. **Wakelock_plus activo durante el tracking del corredor** (si no, Android pausaría el GPS con la pantalla apagada/bolsillo y los km dejarían de contar). El espectador carga el historial con `?recent=true` para ver el tramo actual en carreras largas. **Ánimo en vivo**: los espectadores mandan power-ups (🔥💧👏🏁⚡💪 + ánimo de voz) que el corredor escucha por TTS en cola y ve como ráfaga animada; contador "energía del público" y recap al final (ver abajo y `docs/LIVE_CHEERS.md`). **Funciones de carrera** (`docs/RUN_FEATURES.md`): botón SOS + alerta automática por caída/inactividad (WhatsApp con ubicación, banner `sosAlert` a espectadores), coach de voz 🎙️ ("¿cómo voy?"), clima/UV/aire con mejor hora (Open-Meteo), banner "Pendientes de subir", récords automáticos al cerrar (confeti + voz + medalla), segmentos, km de zapatilla y marcado del plan; video 3D vertical para Reels desde el visor web (.mp4 cuadro a cuadro con WebCodecs + `public/vendor/mp4-muxer.mjs`, todo el recorrido)
- **Gimnasio** (tab 2) — GymScreen: racha semanal, rutinas, ejercicios, calentamientos guiados (brazos, piernas, cuerpo completo, correr, nadar, bici; `lib/data/warmups.dart`), importar/exportar .csv, flujo 3-pasos nueva rutina
- **Coach** (tab 3) — ChatScreen (con acceso al Coach de maratón arriba): Coach IA con Gemini (Google AI), chat funcional con memoria persistente y RAG sobre ejercicios
- **Perfil** (tab 4) — MenuScreen: identidad y nivel, liga; Actividad (Estadísticas, Mi progreso, Peso y medidas — ver docs/BODY.md, Nutrición — ver docs/NUTRITION.md, Rutas y portadas), Comunidad (Amigos, Clubes, Retos), Recompensas (Billetera, Sprint — ver docs/GAME.md), Cuenta (editar perfil, cerrar sesión, eliminar cuenta)

**Escritorio / Panel** (ancho ≥ 900 px, `Breakpoints.wide`): menú lateral `DesktopSideNav` en vez de la barra inferior, pestañas móviles centradas a 760 px y sección *Panel* con `MainShell.tabClubs` (5), `tabAnalysis` (6, comparar carreras) y `tabCoachPanel` (7, panel del coach), solo escritorio,: `ClubPanelScreen` a tres columnas (clubes · detalle · miembros y organizadores). Roles de club creador/organizador/miembro (`backend/utils/clubRoles.js`). PWA instalable (`web/manifest.json`). Ver `docs/PANEL.md`.

Barra inferior: `NavigationBar` M3 con fundido entre tabs (FadeTransition sobre el IndexedStack, conserva estado). Tracking: los errores transitorios del socket van a `TrackingProvider.notice` → SnackBar vía `TrackingNoticeListener` (nunca reemplazan mapa/chat); banner "Reconectando…" con el evento interno `connection`. Al terminar una carrera, el resumen ofrece "Crear portada" (`CoverEditorScreen.forRun`). **Diseños para compartir** (fase A-1 de `docs/IMPLEMENTACIONES_FUTURAS.md`), dentro del mismo generador: Línea de Arte, Ritmo en Color (ritmo por punto desde las horas del GPS), Sticker de Datos (PNG transparente) y Ánimos del Público (solo si hubo ánimos); en `lib/widgets/aura_share_templates.dart`, lógica pura en `lib/utils/share_route.dart`, test `test/share_designs_test.dart`. Admiten historia 9:16, post 4:5 y cuadrado 1:1 (`ShareFormat`; las demás plantillas siempre 9:16). "Ocultar inicio y fin" (200 m, activo por defecto) recorta el trazado en todas las plantillas. Usan las fuentes empaquetadas (sin internet) y la marca "HybridPace". **Galería**: `CoverEditorScreen` abre una galería con todos los diseños; arriba, burbujas para filtrar por grupo (`ShareGroup` en `route_card_template.dart`: Todos · Serio · Minimalista · Con tu foto · Sobre video · Sin fondo · Creativo · Hecho en Perú · Clásicas; un diseño puede estar en varios), luego formato y «Tu foto»; tocar uno abre una hoja con vista grande + Descargar / Compartir / Editar (el carrusel queda como editor). **Bocetos** (`docs/Bocetos de portadas — HybridPace.pdf`, `lib/widgets/aura_photo_templates.dart`): Ruta-firma, Pulso de ritmo (solo si hay parciales por km), Constelación, Línea de metro, Boleto de combi, Recorte de periódico, Oferta de bodega y Tablero de auto; todo en los bordes, sobre la foto, en 9:16/4:5/1:1. Usan `AuraData.pointKm`/`kmSplits` (calculados antes de ocultar inicio y fin) y fuentes empaquetadas Caveat, Permanent Marker y DM Serif Display. **Sobre video** (Android/iOS/macOS, no web): se elige un video, el diseño se dibuja sin fondo (`CoverStyle.hideBackground`) encima y `VideoCoverRenderer` (`pro_video_editor`, codificador nativo, sin FFmpeg) exporta un .mp4 de 1080 px con recorte centrado, máx. 60 s y el audio original (`VideoCoverSheet`). Solo los diseños de `ShareGroup.video`. **Estudio** (antes Share Aura, `ShareAuraScreen` desde el detalle de una ruta) carga mapa y textura y muestra esa misma galería con «Card con imagen». Las clásicas Cartógrafo, Diario, Línea de tiempo y Cyber HUD están en `aura_pro_templates.dart` en unidades `u` (antes px fijos: se cortaban); Distancia Rey se dibuja en un lienzo 360×640 escalado. Diseños pro en `lib/widgets/aura_pro_templates.dart`: sin fondo (Texto limpio, Banda de datos, Solo ruta, Etiqueta) y con foto (Editorial, Suizo, Marco, Ficha técnica). El PNG exportado sale a sangre (`AuraCardBuilder.cornerRadius: 0`, el redondeo va fuera del `RepaintBoundary`).

## Comandos

```bash
# Backend
cd backend && npm run dev              # Iniciar servidor (puerto 3000)
cd backend && npm run seed             # Poblar DB con usuarios + 27 ejercicios predefinidos
cd backend && npm run sync-exercises   # Sincronizar 1327+ ejercicios desde WorkoutX API (manual)
cd backend && npm run dedup-exercises  # Eliminar ejercicios duplicados y actualizar referencias
cd backend && npm test                 # Tests del motor de progresión de carga (node:test)

# Flutter (Android - dispositivo físico)
cd app_pasos
flutter run --dart-define=BACKEND_URL=http://192.168.18.15:3000/api

# Flutter (Android - emulador)
flutter run --dart-define=BACKEND_URL=http://10.0.2.2:3000/api

# Build APK para compartir (con Render)
flutter build apk --dart-define=BACKEND_URL=https://app-pasos-za8s.onrender.com/api

# Verificar código
flutter analyze
```

## Funcionalidades

### Sistema de Pasos y Retos
- Registrar pasos diarios en retos contra amigos
- Challenges con código de invitación (6 chars)
- Calendario mensual de pasos
- Estadísticas semanales/mensuales con gráfica de barras

### Sistema de XP y Niveles
- 1 XP por cada 10 pasos registrados
- Nivel 0→1: 1,000 XP. Fórmula: XP_total(L) = 1000 × L × (L+1) / 2
- Recompensas cada 10 niveles: título + avatar (Caminante, Maratonista, Ultramaratonista, Leyenda, Titán)
- Vista de progreso y recompensas en el perfil

### Economía de pasos (monedero)
- Los pasos registrados son moneda: saldo = pasos ganados (máx. por día entre retos, nunca baja) − gastos ± apuestas
- Tienda (`/api/wallet`): skins y estelas del Sprint, 5 portadas premium del Estudio (Revista/Minimal/Polaroid gratis), packs de stickers
- Retos con apuesta: ambos apuestan N pasos, el ganador se lleva 2N; empate/borrado → reembolso. Escudo en el Sprint con ≥ 8.000 pasos hoy
- Flutter: `WalletProvider` (cada pantalla llama `ensureWalletLoaded(context)` en post-frame), `WalletScreen()` en `lib/screens/wallet/wallet_screen.dart`. Detalle: `docs/WALLET.md`

### Módulo Gimnasio
- **Librería de ejercicios**: 1,327+ ejercicios desde WorkoutX API con GIFs animados y nombres/descripciones en español, en 4 categorías (calentamiento, fuerza, cardio, flexibilidad) + 322 ejercicios predefinidos en español del seed
- **Rutinas**: flujo de 3 pasos para crear rutinas — (1) seleccionar ejercicios en `ExerciseLibraryScreen`, (2) configurar nombre/series/reps/descanso global en `RoutineConfigScreen`, (3) confirmar y guardar en `RoutineConfirmScreen`. Editar rutinas existentes con `RoutineBuilderScreen`.
- **Workout**: tocar una rutina abre `RoutineDetailScreen` (ejercicios, editar/eliminar arriba a la derecha, iniciar). `WorkoutScreen` en lista con tabla Serie · Anterior · kg · Reps · ✓ por ejercicio, tipos de serie (calentamiento/drop/al fallo), nota fija por ejercicio, calculadora de discos y descanso automático (basado en DateTime.now(), preciso con el celular bloqueado); al terminar, `WorkoutSummaryScreen` (volumen, récords, contra la sesión anterior, compartir). Detalle: `docs/GYM_MODULE.md`
- **Progresión de carga**: el workout registra peso y reps reales por serie (`setLogs`); el motor `backend/services/progressionService.js` (doble progresión, puente en saltos > 20 %, estancamiento → −10 %, calibración de la base) guarda `ExerciseProgress` y la app precarga el peso sugerido, muestra "Objetivo de hoy" y "Próxima sesión". Rango e incremento por ejercicio en el editor de rutinas. Detalle: `docs/GYM_MODULE.md`
- **Racha semanal**: seguimiento de semanas consecutivas entrenando (limitado a 52 workouts)
- **Wakelock**: pantalla encendida durante el workout
- **Alarma**: sonido al terminar cada timer. Voz y pitidos bajan la música de otras apps en vez de pausarla (`TtsService` con `focus: true`, `lib/services/audio_ducking.dart`)
- **Cuenta atrás** para ejercicios por tiempo (`reps: "45s"`): 5 s de preparación + la serie, se marca sola. Calculadora de discos en kg y lb
- **Entrenamiento a prueba de cierres**: `WorkoutScreen` guarda un borrador en disco (`lib/services/workout_draft.dart`) y `MainShell` lo reabre si Android cerró la app en segundo plano. Detalle: `docs/GYM_MODULE.md`

### Módulo Chat / Coach IA
- **RAG con base de conocimiento propia, funciona sin IA** (ver `docs/COACH_RAG.md`): `backend/data/knowledgeBase.js` (running, fuerza, nutrición, salud, uso de la app) indexada con BM25 en `services/knowledgeBase.js` + intenciones deterministas (calculadora de ritmo, predicción Riegel, IMC, agua, calorías y datos del usuario: pasos, última/mejor carrera, km del mes, gimnasio, nivel, retos). Con Gemini: los fragmentos y el dato calculado van al prompt y se citan las fuentes (`mode: 'ai'`). Sin API key, sin cuota, con error o con el interruptor **"Sin IA"** de la app (`offline: true`): responde la base (`mode: 'kb'`). Nunca deja al usuario sin respuesta por la IA. La app muestra 🤖/📚, fuentes y preguntas sugeridas.
- **Coach compañero en Inicio** (`lib/widgets/coach_companion_card.dart` + avatar `lib/widgets/coach_avatar.dart`, ver `docs/COACH_COMPANION.md`): sabe qué toca hoy (plan o semana tipo) y si ya entrenaste; pregunta "¿ya entrenaste?" / "¿cómo te fue?", responde con las reglas del coach, guarda el diario (`DailyCheck`) y lo deja en el chat (`mode: 'coach'`) y en su contexto. **Recordatorios** locales opcionales (`lib/services/coach_reminders.dart`, `flutter_local_notifications` 22.3.x: la 23 exige AGP 9): "Hoy toca…", "¿Ya entrenaste?" y check-in del domingo, programados con `GET /api/coach/upcoming`
- **Intenciones de carrera**: `planToday` ("¿qué me toca hoy?"), `myDiary` ("¿cómo me fue?"), `weeklyVerdict` ("¿cómo voy esta semana?", último check-in), `injuryRisk`, `myRecords` (ver `docs/RUN_FEATURES.md`)
- **Coach de maratón** (`lib/screens/coach/`, ver `docs/RUNNING_COACH.md`): perfil de corredor (lesiones, FC suave propia, marcas, objetivo, ritmos, semana tipo, días especiales, reglas), check-in del domingo → veredicto SEGUIR/MANTENER/BAJAR/PARAR/NO ENTRENAR + cambios día a día + una cosa a vigilar (`services/weeklyCoach.js`), bitácora del running (historial + dolor/sueño) e importación de la hoja de plan propia. El perfil entra como contexto del chat
- **Coach IA**: chatbot con Gemini (Google AI) integrado vía backend Express
- **RAG**: recupera ejercicios relevantes de MongoDB + datos del usuario (nivel, racha, rutinas, PRs) como contexto en cada mensaje
- **Memoria persistente**: conversaciones guardadas en MongoDB (`ChatConversation`), se retoman al abrir la app
- **System prompt**: el coach solo recomienda ejercicios que existen en la base de datos, personaliza según nivel y progreso del usuario
- **Búsqueda inteligente**: detecta categorías (fuerza/cardio/etc.) y grupos musculares del mensaje del usuario

### Sistema de Logros de Peso
- Logros automáticos al levantar 25/50/75/100/150/200 kg en un ejercicio
- Vista en perfil con progreso hacia el siguiente logro

### Entrada y bienvenida
- El splash entra de inmediato si hay sesión y despierta el backend en segundo plano; solo los enlaces `/track/CODE` esperan al servidor.
- Tras crear la cuenta, `WelcomeScreen` hace tres preguntas que se pueden saltar (qué hacer primero, objetivo, días por semana). Guarda `sports_hub_sport`, `User.goal` y `weeklySessions`, y abre la pestaña elegida. La entrada de coach no la muestra.
- Perfil: cerrar sesión y editar perfil viven solo en la sección *Cuenta*.

### Autocompletar de contraseñas
- Login y registro van dentro de un `AutofillGroup` con `autofillHints`: `username`/`password` en el login, `newUsername`/`newPassword` en el registro. Al entrar o crear la cuenta se llama `TextInput.finishAutofillContext()` antes de navegar. Así Google Contraseñas (Android), el llavero de iCloud y el navegador sugieren y ofrecen guardar. No quitar el grupo ni navegar antes de cerrar el contexto.

## Backend Rutas

| Ruta | Métodos |
|---|---|
| `/api/auth` | POST register (opcional `accountType: 'athlete'\|'coach'`, `avatar: runner\|fire\|star\|crown`), POST login, GET/PUT profile, POST delete-account `{password}` (borra la cuenta y sus datos, `services/accountDeletion.js`; **todo modelo nuevo con datos de usuario va en `OWNED` o `SHARED`**, ver `docs/PUBLIC_WEB.md`), POST coach (marca la cuenta como coach; entrada "Soy coach", ver `docs/PUBLIC_WEB.md`) |
| `/api/challenges` | POST create (opcional `wager` en pasos), POST join (apuesta lo mismo), GET list/detail (liquidan apuestas de retos terminados; `winner` null sin pasos o en empate, `utils/challengeWinner.js`), POST leave, DELETE (reembolsan) — ver `docs/WALLET.md` |
| `/api/steps` | POST save, GET list/calendar, GET analytics |
| `/api/xp` | GET xp+level+progress, GET rewards, POST claim, GET weight-rewards |
| `/api/gym` | GET exercises, CRUD routines (opcional `repsMin`/`repsMax`/`incrementKg`), POST workouts (opcional `routineId`, `setLogs` con `type`; responde `progression` y `summary`), GET streak, GET/POST personal-records, GET progress, PUT progress/:exerciseId — progresión de carga; GET routines/template, GET routines/export, POST routines/import (CSV con vista previa y búsqueda de imagen) — ver `docs/GYM_MODULE.md` |
| `/api/chat` | POST send message `{message, offline?}` → `{reply, mode: 'ai'\|'kb', sources, suggestions, notice}`, GET suggestions, GET history (mensajes con `mode`/`sources`), DELETE history — ver `docs/COACH_RAG.md` |
| `/api/tracking` | POST create (crea sala con código; con `eventRegistration: {code, doc}` es la carrera de un evento en vivo: tiempo por GPS al cerrar), POST join (valida sala; finalizada → 200 con `ended: true`), GET sessions (historial del usuario, sin eliminadas, + `trashCount`), papelera 15 días: DELETE sessions/:code (mueve a papelera; 409 si está activa), GET/DELETE sessions/trash (listar con `daysLeft` / vaciar), POST sessions/:code/restore, DELETE sessions/:code/permanent — purga de vencidas cada 6 h y al abrir la papelera (`utils/trackingTrash.js`, borra también puntos GPS y chat); las eliminadas dan 404 a espectadores, GET/:roomCode, POST/:roomCode/close, GET/:roomCode/history (`?full=true` = todo el recorrido muestreado), GET/:roomCode/messages, GET/:roomCode/cheers (recap de ánimos), POST/DELETE /:roomCode/route (ruta .gpx planificada, ≤3000 pts; GET /:roomCode incluye `plannedRoute`), POST /:roomCode/locations `{points}` (lote GPS del corredor, ≤500, idempotente por timestamp; reabre salas `autoClosed` si los puntos son recientes y reprograma el cierre por desconexión; límite propio 120/min por token, fuera del límite general). `/close` acepta `{totalDistance}` (km locales del corredor) |
| `/api/wallet` | GET saldo + movimientos + inventario + equipado, GET catalog (tienda), POST purchase `{itemId}`, GET inventory, POST equip `{slot, itemId}` — economía de pasos, ver `docs/WALLET.md` |
| `/api/game` | GET fuel (intentos por pasos de hoy + `shield` si ≥ 8.000 pasos hoy), POST play (guarda partida, XP si nivel ≥ 5), GET leaderboard (mejor por usuario + `me`), GET multiplier-status — ver `docs/GAME.md` |
| `/api/training` | GET/PUT profile (FC máx/reposo, días/semana, objetivo), GET summary (CTL/ATL/TSB, ACWR, VDOT, predicciones, plan semanal), CRUD sessions (manual + anotaciones RPE/sensación/notas/tipo), GET strava/activities (elegir), POST strava/import `{activityIds}` (≤15, detalle con splits/vueltas), POST sessions/gpx (subir .gpx ≤15 MB, o `fit` = .fit / .zip de Garmin en base64) — ver `docs/TRAINING.md` |
| `/api/run-workouts` | CRUD de rutinas de correr, trail, bici y natación (`sport`; pasos: calentamiento/tramo/series/técnica/enfriamiento; D+, estilo, material y «sales cada» según el deporte; `GET ?sport=`) + GET /:id con historial y tendencia (ritmo, km/h en bici, /100 m al nadar) — ver `docs/TRAINING.md` |
| `/api/leagues` | GET current (mi grupo semanal: standings, zonas, puntos, tiempo restante, `pendingResult`), GET history, POST ack-result — ligas semanales America/Lima, unión/cierre perezosos, ver `docs/LEAGUES.md` |
| `/api/runs` | GET records (mejores 1K/5K/10K/21K/42K), GET stats `?tz&weeks` (dashboard + riesgo de lesión), GET feed (amigos, 21 días), POST /:code/react `{type}`, GET compare `?codes=A,B,C` (mías o públicas de amigos; ruta, parciales, ritmo, altitud, fantasma) — ver `docs/RUN_FEATURES.md` y `docs/PANEL.md` |
| `/api/social-runs` | GET `?lat&lng&radiusKm&days&kind=social\|race&free=1` (social runs y carreras cercanas, copiadas cada 12 h de x1platano.com: solo hechos + enlace a la fuente; `SOCIAL_RUNS_SYNC=off` lo apaga) — ver `docs/SOCIAL_RUNS.md` |
| `/api/shoes` | CRUD zapatillas (km, aviso 600 / cambio 800) |
| `/api/segments` | GET cercanos o míos, POST crear (detecta tus últimas 20 carreras), GET /:id leaderboard, DELETE |
| `/api/coach` | GET/PUT profile (perfil de corredor), GET weekly `?week&tz` (foto de la semana + check-in), POST weekly (guarda check-in → `decision` + `reply`), GET checkins (bitácora), DELETE checkins/:id — ver `docs/RUNNING_COACH.md`; avatar de Inicio: GET/POST/DELETE today, GET days (diario), GET upcoming (recordatorios), GET calendar `?week&tz` (semana completa: gimnasio + carreras + Strava/manual + bitácora sin duplicados, y lo que toca; `services/weekCalendar.js`) — ver `docs/COACH_COMPANION.md` |
| `/api/plan` | GET plan activo + hoy, POST generar (`preview` opcional; respeta la semana tipo del perfil), POST import `{text, raceDate?, raceName?, goalKm?, preview?}` (hoja propia, `source: 'imported'`; planes de grupo `source: 'coach'` + `group`; sesiones con `gymRoutine` opcional), PATCH sessions/:sid, DELETE; bitácora: GET journal (meta, semanas que faltan, avance), POST log (.gpx/manual), DELETE log/:id, POST strava-sync; GET trae `coach` (ritmos, comentarios sin leer) si el plan es de un grupo; GET/POST comments (conversación con el coach); solicitudes de cambio al coach, 5 al mes: GET/POST change-requests `{date, reason, wanted?}`, DELETE change-requests/:rid |
| `/api/clubs` | GET mis clubes (con `role`), POST crear, POST join, GET/PUT /:id (ranking, meta, causa solidaria, en vivo; `role`/`canManage`; PUT para creador u organizador), POST /:id/leave (hereda el primer organizador), GET /:id/members (roles), PUT /:id/admins/:userId `{admin}` (solo creador); salidas grupales: GET/POST /:id/outings (únicas o recurrentes), GET/PUT/DELETE /:id/outings/:oid, POST …/rsvp `{going, paceGroup}`, POST …/checkin (GPS ≤ 300 m o pasar lista), GET /:id/series, DELETE /:id/series/:sid, GET /:id/attendance; eventos con inscripción: GET/POST /:id/events, GET/PUT/DELETE /:id/events/:eid, GET …/registrations, PATCH …/registrations/:rid, GET …/registrations/:rid/proof, POST …/bibs, POST …/checkin `{code o bib}`, GET …/export (CSV), GET/PUT …/results, POST …/results/publish, PUT …/live (evento en vivo: salida, meta, ruta, largada), POST …/results/gps (tiempos por GPS); GET my-outings (salidas a las que voy, para recordatorios); tracking avanzado: GET /:id/live `?since&known` (mapa en vivo incremental), GET /:id/dashboard `?weeks&tz`; grupos de entrenamiento y panel del coach: GET coaching, GET/POST /:id/groups, PUT/DELETE /:id/groups/:gid, POST …/join, POST …/leave, PUT …/coaches/:userId, PUT/DELETE …/plan (sincroniza a quienes lo siguen), POST …/plan/follow, GET …/athletes (carga y cumplimiento), GET …/athletes/:uid (detalle), POST/DELETE …/athletes/:uid/comments, PUT/DELETE …/athletes/:uid/paces, PATCH …/athletes/:uid/change-requests/:rid `{status, reply?, session?}` (responder la solicitud de cambio), PUT/DELETE …/athletes/:uid/nutrition (plan de comidas del atleta hecho por el coach), POST …/plan/template, POST …/plan/from-template, GET …/report.csv, GET/DELETE plan-templates — ver `docs/PANEL.md` |
| `/api/import` | GET prompt `?only&tz` (prompt para la IA), POST `{text, preview?, include?}` — importación unificada: plan de carrera (días correr + gym) + rutinas de gimnasio + rutinas de correr + plan de comidas (`nutrition`, `?only=nutrition`) en un solo pegado; también acepta la hoja del plan y el CSV de rutinas — ver `docs/PANEL.md` |
| `/api/public` | Sin login (página `/e/:slug` = `public/event.html`): GET events/:slug, POST events/:slug/register, GET registrations/:code?doc=, POST registrations/:code/payment, GET registrations/:code/qr.svg?doc=, GET events/:slug/results (si están publicados), GET events/:slug/live `?since&known` (mapa del evento en vivo, página `/e/:slug/vivo` = `public/event-live.html`) — rate limit por IP, ver `docs/PANEL.md` |
| `/api/safety` | GET/PUT contacts, POST sos (emite `sosAlert`), POST sos/resolve (emite `sosResolved`) |
| `/api/body` | GET `?days&tz` (registros con tendencia + resumen: kg/semana, IMC, objetivo con fecha estimada, avisos, medidas), PUT profile `{heightCm, goalWeightKg, goalDate, shareWithCoach}`, POST entries (uno por día, reemplaza), DELETE entries/:date — opt-in para coaches (`body` en el detalle del atleta), ver `docs/BODY.md` |
| `/api/nutrition` | GET day `?date&tz` (tipo de día según el plan, objetivos por kg, plan de comidas del día, registro, totales, plan de carrera si faltan ≤ 14 días), PUT days/:date `{meals, waterMl, note}`, POST days/:date/water `{ml}`, GET race `?distanceKm&targetMin&gelCarbsG` (carga, desayuno, geles por minuto y km, líquidos, recuperación), GET/PUT/DELETE plan — ver `docs/NUTRITION.md` |

**Tracking en vivo**: usa Socket.IO (no WebSocket crudo). El frontend conecta con `socket_io_client` enviando `auth.token` + query `roomCode`/`isRunner`. El corredor **sube sus puntos por HTTP** (`POST /tracking/:roomCode/locations`), no por el socket; el socket del corredor queda para chat y ánimos. Eventos: `locationUpdate`, `locationBatch` (server → espectadores; como evento cliente → server con ack se mantiene solo por compatibilidad con APKs antiguas), `routeUpdated`, `trackingResumed`, `chatMessage`, `powerUp`, `trackingStopped`, `userJoined/Left`, `sosAlert`, `sosResolved`, `feedReaction`. `POST /close` devuelve además `newRecords`, `segments`, `shoe`, `plan` (post-proceso idempotente en `services/runPostProcess.js`). Data lake anonimizado: `node scripts/export-datalake.js` (ver `docs/DATA_LAKE.md`).

**Robustez con mala señal**: `lib/services/location_uploader.dart` encola cada punto GPS **en disco** (`getApplicationSupportDirectory()/tracking_queue/<ROOM>.json`, escritura atómica) y lo sube por HTTP en lotes de 200 cada 5 s con backoff hasta 15 s (404/403 descartan la cola). Si Android cierra la app, la cola sobrevive: `drainOrphans()` la sube al abrir la pestaña Tracking (colas de > 3 días se borran). Ingesta compartida en `backend/utils/locationIngest.js`. El socket reintenta para siempre y un fallo de red en el primer intento no aborta la carrera; ping del server 20 s + 20 s. **Ahorro de batería**: antes de correr se ofrece quedar fuera de la optimización (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, canal nativo `app_pasos/battery` en `MainActivity.kt`, diálogo en `lib/widgets/battery_optimization_prompt.dart` con consejos por marca); sin cable, Doze y las capas de Xiaomi/Samsung/Huawei cortaban GPS/datos. Para probar en la calle el backend tiene que ser accesible desde internet (Render o un túnel): una IP `192.168.x.x` solo existe en tu WiFi. **Probar sin salir a caminar**: en builds de desarrollo (`flutter run`, o con `--dart-define=GPS_SIMULATOR=true`) el hub muestra "Probar con recorrido simulado": `lib/utils/gps_simulator.dart` genera fixes realistas (precisión 4–12 m, ruido, velocidad ±10 %) a 5/10/13/29 km/h (ritmo 11:54/5:57/4:38/2:05 min/km; el diálogo muestra ambos: ritmo más bajo = más rápido), siguiendo el GPX si se carga o un rectángulo de ~1,3 km desde la última posición conocida; todo lo demás es real (km, subida HTTP, espectador). Sala titulada "Prueba simulada". Un APK release no lo muestra. El tracking muestra **solo ritmo (min/km)** al correr y **km/h en bici** (`TrackingSession.sport`: `run|trail|ride`, lo manda `POST /tracking/create` desde el selector de Deportes; `lib/utils/live_speed.dart`) en corredor, espectador y resumen. Las salidas en bici no suman récords, zapatillas, plan, segmentos, feed ni estadísticas de carrera (`sport: { $ne: 'ride' }`). La pantalla del corredor muestra `GPS ±N m` (verde ≤ 15, ámbar ≤ 30, rojo > 30 = no suma km) y un aviso si el GPS está impreciso. Distancia con `lib/utils/distance_accumulator.dart` (ignora fixes > 30 m de precisión, puentea huecos sin señal en línea recta, no suma el GPS quieto); watchdog reinicia el stream si no hay fixes en 90 s. **GPS crudo en Android**: `LocationService` fusiona el stream de geolocator (Google Fused) con fixes directos de `LocationManager.GPS_PROVIDER` (canal nativo `app_pasos/raw_gps`, `RawGpsStreamHandler.kt`); con WiFi apagado Fused retenía los fixes minutos ("Sin señal GPS") aunque el chip los tenía. El servidor espera 20 min sin el corredor antes de cerrar la sala (`autoClosed`) y la reabre si vuelve (`trackingResumed`). Modo bolsillo (pantalla negra, desbloqueo manteniendo 2 s). Ruta GPX: `lib/utils/gpx.dart` (parser + progreso sobre la ruta), visor en Rutas (`GpxViewerScreen`). **Mapa del corredor** (`lib/widgets/runner_route_map.dart`): ruta planificada, recorrido y flecha con rumbo; sigue al corredor, "rumbo arriba" opcional y pantalla completa. **Fuera de ruta**: `TrackingProvider._checkOffRoute` avisa por voz + vibración a > 50 m (2 fixes ≤ 30 m de precisión, solo tras haber pisado la ruta) y "Volviste a la ruta" a < 25 m. **Mapas sin conexión** (`lib/services/map_tile_cache.dart`): teselas de OpenStreetMap en disco (`map_tiles_osm/z/x/y.png`; en Flutter Web, Esri sin caché), lectura disco primero (`CachedTileProvider`). CARTO ya exige API key (devolvía la imagen "API KEY REQUIRED"): no volver a usarlo sin key. Al cargar un GPX se descarga un corredor alrededor de la ruta, ≤ 250 teselas de zoom ≥ 13 por la política de OSM (`planPrefetch`: 400 m hasta zoom 16, y reduce margen/zoom en rutas largas), y en Rutas → visor GPX está "Guardar mapa para usar sin datos" para hacerlo antes de salir. Tests: `test/tracking_gps_test.dart`, `test/location_uploader_test.dart`, `backend/tests/plannedRoute.test.js`, `backend/tests/locationIngest.test.js`.

**Nombre del espectador (obligatorio)**: para ver al corredor y entrar al chat hay que poner un nombre (2–30 caracteres, con letra/número; "Invitado" no vale). El servidor lo exige en el handshake: invitado sin nombre válido → `connect_error` `NAME_REQUIRED`; con cuenta puede mandar `spectatorName` en el query (si no, usa el del perfil) y se guarda en `socket.displayName` (chat y ánimos). Lógica en `backend/utils/spectatorName.js` ↔ `lib/utils/spectator_name.dart` ↔ `normalizeName` de `track.html` (mantener sincronizados). App: el diálogo "Unirse" pide código + nombre; el enlace público muestra una puerta de nombre (`TrackingSpectatorScreen(asGuest: true)`); el último nombre se recuerda (`spectator_name` en SharedPreferences / `guestName` en localStorage).

**Ánimo en vivo (power-ups)**: espectadores (invitados incluidos, también desde `public/track.html`) emiten `powerUp {type, text?}` — tipos `turbo 🔥, agua 💧, aplausos 👏, ultimoKm 🏁, ritmo ⚡, fuerza 💪, voz 🎙️` (texto ≤80 chars). Server valida tipo, rate limit 1/5 s por socket (`error` con `code: 'POWERUP_COOLDOWN'`, `retryInMs`), persiste en `LiveMessage` (`kind: 'powerUp'`, `powerUpType`) y emite a la sala con `speech` (texto TTS) + `stats` (total, fans, top supporter). Corredor: TTS en cola (`TtsService.enqueue`) + overlay animado (`PowerUpBurstOverlay`). Espectador: `PowerUpBar` con anillo de cooldown + háptica. `POST /close` incluye `cheers` (recap) y `GET /sessions` incluye `cheersCount`. Catálogo en `backend/utils/powerUps.js` ↔ `lib/models/power_up.dart` (mantener sincronizados). Detalle: `docs/LIVE_CHEERS.md`.

## Índices MongoDB

| Colección | Índice | Query que optimiza |
|---|---|---|
| Challenge | `{ creator: 1, status: 1 }` + `{ opponent: 1, status: 1 }` | Listar retos del usuario por status |
| Exercise | `{ category: 1, name: 1 }` + text index en `name`/`nameSpanish` | Filtrar y buscar ejercicios |
| Workout | `{ user: 1, date: -1 }` | Cálculo de racha semanal + listar workouts |
| Routine | `{ user: 1, createdAt: -1 }` | Listar rutinas del usuario |
| StepEntry | `{ challenge: 1, date: 1 }` | Calendario y analytics de retos |
| ChatConversation | `{ user: 1 }` (unique) | Obtener/conversación del usuario |
| ExerciseProgress | `{ user: 1, exercise: 1 }` (unique) | Estado de progresión de carga por ejercicio |
| Wallet | `{ user: 1 }` (unique) | Monedero de pasos (saldo atómico + diario `ops`) |
| WalletTransaction | `{ user: 1, key: 1 }` (unique) + `{ user: 1, createdAt: -1 }` | Idempotencia del ledger + historial |
| DailyStepCredit | `{ user: 1, day: 1 }` (unique) | Pasos acreditados por día (sin doble conteo) |
| TrackingSession | `{ runner: 1, deletedAt: 1, startedAt: -1 }` + `{ deletedAt: 1 }` (parcial) + `{ event: 1, status: 1 }` (parcial) | "Mis carreras" sin eliminadas + purga de la papelera + mapa en vivo de un evento |
| LiveMessage | `{ roomCode: 1, timestamp: 1 }` + `{ roomCode: 1, kind: 1 }` | Chat de la sala + stats/recap de ánimos |
| TrainingSession | `{ user: 1, startDate: -1 }` + `{ user: 1, stravaActivityId: 1 }` (unique, parcial) | Sesiones de entrenamiento + importación Strava sin duplicar |
| TrainingProfile | `{ user: 1 }` (unique) | Perfil de entrenamiento (FC, objetivo) |
| LeagueGroup | `{ week: 1, division: 1, seq: 1 }` (unique) | Buscar grupo con cupo / crear el siguiente sin duplicar |
| LeagueMembership | `{ user: 1, week: 1 }` (unique) + `{ user: 1, weekStart: -1 }` + `{ group: 1 }` | Membresía semanal, semana anterior, miembros del grupo |
| RunRecord | `{ user: 1, distance: 1 }` (unique) | Mejor marca por distancia |
| Segment / SegmentEffort | bbox (`minLat`…`maxLng`) + `{ segment: 1, elapsedSec: 1 }` + `{ segment: 1, sessionCode: 1 }` (unique) + `{ user: 1, date: -1 }` | Segmentos cercanos + leaderboard + historial |
| TrainingPlan | `{ user: 1, active: 1 }` | Plan activo |
| Club | `{ code: 1 }` (unique) + `{ members: 1 }` | Unirse por código, mis clubes (`admins` = organizadores, sin índice) |
| SocialRun | `{ source: 1, externalId: 1 }` (unique) + `{ startAt: 1 }` | Social runs externos sin duplicar + próximos por fecha |
| Shoe | `{ user: 1 }` | Zapatillas del usuario |
| ClubOuting | `{ club: 1, date: 1 }` + `{ series: 1, date: 1 }` (unique, parcial) | Salidas del club por fecha + generación idempotente de recurrentes |
| OutingSeries | `{ club: 1, active: 1 }` | Salidas recurrentes activas del club |
| ClubEvent | `{ slug: 1 }` (unique) + `{ club: 1, date: -1 }` | Enlace público + eventos del club |
| EventRegistration | `{ code: 1 }` (unique) + `{ event: 1, status: 1, createdAt: -1 }` + `{ event: 1, data.docNumber: 1 }` (unique, parcial: activas) + `{ event: 1, bib: 1 }` (unique, parcial) | Consulta por código, listas, un documento por evento, dorsales sin repetir |
| PaymentProof | `{ registration: 1 }` (unique) | Comprobante de pago (imagen) aparte de la inscripción |
| TrainingGroup | `{ club: 1, name: 1 }` (unique) + `{ members: 1 }` | Grupos del club sin nombres repetidos + grupos de un atleta |
| SessionComment | `{ group: 1, athlete: 1, date: 1, createdAt: 1 }` + `{ athlete: 1, fromCoach: 1, readAt: 1 }` | Conversación por día + sin leer del atleta |
| PlanTemplate | `{ owner: 1, name: 1 }` (unique) | Plantillas de un coach sin nombres repetidos |
| ChangeRequest | `{ athlete: 1, month: 1, status: 1 }` + `{ group: 1, athlete: 1, createdAt: -1 }` + `{ group: 1, status: 1 }` + `{ athlete: 1, date: 1 }` (unique, parcial: pendientes) | Cupo de 5 cambios al mes, solicitudes de un atleta, pendientes del grupo, una pendiente por día |
| BodyEntry | `{ user: 1, date: -1 }` (unique) | Un registro de peso/medidas por día + rango de fechas |
| BodyProfile | `{ user: 1 }` (unique) | Objetivo de peso y permiso para el coach |
| NutritionPlan | `{ user: 1 }` (unique) | Plan de comidas por tipo de día |
| NutritionDay | `{ user: 1, date: -1 }` (unique) | Comidas y agua de un día |

## Performance

### Flutter
- **Cliente HTTP compartido** (`lib/config/http_client.dart`, `apiHttp`): todas las llamadas reutilizan la conexión (keep-alive) en vez de abrir DNS+TCP+TLS por petición (con RTT de 150 ms: 315 → 168 ms por petición). Reintenta una vez solo GET/HEAD si la conexión reutilizada estaba cerrada. **No uses `http.get/post` sueltos**: usa `apiHttp.get/post`.
- **Tabs diferidos**: `MainShell` construye cada tab al visitarlo por primera vez (luego conserva estado). Al abrir la app solo salen las 5 peticiones de `_initProviders` (retos, pasos, XP, chat, rutas); Gimnasio, Tracking y Explorar piden lo suyo al abrirlos.
- **Health check**: no bloquea startup (fire-and-forget con timeout 5s en `splash_screen.dart`)
- **Búsqueda de ejercicios**: debounce de 300ms antes de llamar API
- **Exercise cards**: usan `Selector<GymProvider, double>` para evitar rebuilds innecesarios — solo se rebuildéa el badge de PR cuando cambia ese específico
- **Caché de ejercicios**: SharedPreferences cachea los 1,327+ ejercicios (carga instantánea en segunda visita)

### Backend
- **gzip** (`compression`, umbral 1 KB): JSON/HTML 3–10× más livianos (track.html 16,3 → 5,6 KB).
- **Render gratis se duerme** tras 15 min sin peticiones (despertar = 30–60 s). Para evitarlo, `.github/workflows/keepalive.yml` hace GET `/api/health` cada 10 min (el cron de GitHub puede atrasarse y se pausa tras 60 días sin actividad: de respaldo, cron-job.org/UptimeRobot); 750 h/mes gratis alcanzan para 24/7. Render y MongoDB Atlas deben estar en la misma región.
- **XP**: no se recalcula en GET (solo al guardar pasos). Elimina doble agregación por visita al perfil.
- **Streak**: limitado a 52 workouts. No carga todo el historial.
- **Challenges**: winners de challenges finalizados se obtienen con una sola aggregation (N+1 → 1). Detail de challenge usa 1 query en vez de 3.
- **Workout PR**: upserts por ejercicio, cada workout podría optimizarse a `bulkWrite` si escala.

## Seguridad

- JWT almacenado con `flutter_secure_storage` (Android Keystore)
- No hardcodear tokens ni secrets en el código
- Rate limiting: general 300/15 min por IP, login/registro 10/15 min, chat 20/min, ubicaciones del tracking 120/min por token. Respuestas comprimidas con gzip.
