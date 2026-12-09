# Coach compañero (avatar en Inicio)

El coach no se queda esperando en el chat: aparece en **Inicio** como un avatar animado que sabe qué te toca hoy y te pregunta cómo te fue. Lo que respondes queda guardado en un **diario** y el chat lo recuerda.

## Qué hace

- **Sabe qué toca hoy**: la sesión del plan activo (también el plan importado de tu hoja). Si no hay sesión, usa la semana tipo del perfil (por ejemplo "jueves gym piernas"). Sin plan ni perfil, se presenta y te invita a armar el perfil.
- **Ve si ya entrenaste**: carreras de hoy en Entrenamiento (Strava o manual, con FC), carreras de la app y sesiones de gym.
- **Pregunta según la hora y lo que ve**:

| Situación | Ánimo | Burbuja |
|---|---|---|
| Mañana, toca correr | happy | "Ana, hoy toca rodaje suave 8 km. (suave 7:00–7:30/km, < 150 ppm) Ojo con las bajadas por tu rodilla." |
| Tarde, sin nada registrado | curious | "¿Ya entrenaste hoy? Tocaba…" → ✅ Ya entrené / ⏰ Más tarde / ❌ Hoy no |
| Ya hay una carrera hoy | cheer | "Vi tu carrera de 8,2 km a 7:15/km 💪. ¿Cómo te fue?" → 😫 😕 😐 🙂 🤩 |
| Día de descanso | sleepy | "Hoy es descanso 😴" (o "Ayer tocaba fondo 18 km y no vi nada. No lo recuperes hoy") |
| Semana en PARAR o NO ENTRENAR (check-in del domingo) | worried | "Esta semana toca parar y ver al fisio. ¿Cómo te sientes hoy?" |
| Ya respondiste | según la respuesta | Su devolución + ✏️ Cambiar respuesta / 💬 Hablar con el coach |

- **Memoria**: si ayer dijiste que la rodilla estaba en 3/10, hoy pregunta "¿Cómo amaneció?". Si terminaste sin fuerzas o estabas enfermo/a, también hace seguimiento.
- **Domingo**: si falta el check-in semanal, ofrece "📝 Check-in del domingo".
- **Responder**:
  - si entrenaste: cara 1–5, RPE, dolor por lesión activa y notas;
  - si no: motivo (cansancio, dolor, sin tiempo, enfermo/a, clima) y, si es dolor, cuánto.
  - "Más tarde" lo pliega 3 h. Al volver a la app, el coach se actualiza solo.
- **Devolución** (`replyToDaily`) con las reglas del coach:
  - dolor ≥ 4 → parar y fisio;
  - un suave con RPE ≥ 7, una FC por encima de "rápido" o un ritmo más rápido que el suave → la próxima vez más lento;
  - después de un fondo → recuperación con carbohidratos (y tus g/h);
  - si te saltaste la sesión → no se recupera, y el fondo no se mete entre semana;
  - si estás enfermo/a → 48 h sin síntomas;
  - si hiciste más de 125 % de los km → no te pases.

## Dónde queda

- **Diario** (`DailyCheck`, uno por usuario y día local). En Explorar → Coach de maratón → **Diario** (una ficha por día; si la tocas ves qué te dijo).
- **Chat**: la pregunta, tu respuesta y la devolución se agregan a la conversación (`mode: 'coach'`, etiqueta "🏠 Desde Inicio"). Los últimos 7 días entran como contexto para la IA ("DIARIO DEL COACH"). Sin IA, "¿cómo me fue?" o "mi diario" responde con la intención `myDiary`: lista de días, cuántos entrenaste, sensación media y dolor repetido.

## Avatar

`lib/widgets/coach_avatar.dart`: personaje dibujado con `CustomPainter`, sin assets.

- **Siete ánimos**: happy, cheer, curious, proud, calm, worried y sleepy.
- **Animación**: respira y parpadea. Con cheer saluda, con proud aparecen estrellas, con sleepy una "z", con worried una gota y con curious un "?".
- **Personalización**: se mantiene presionado el avatar o se toca el ícono ⚙. Se elige nombre, color y accesorio (vincha, gorra o nada), y se guarda en el teléfono (`SharedPreferences`).
- **Cambiar de diseño**: el avatar definitivo está por decidir. Para usar Rive, Lottie o una ilustración basta con reemplazar el contenido de `CoachAvatar` y mantener `mood` y `size`. Los ánimos llegan del backend (`mood`).
- El mismo avatar aparece en el encabezado del chat.

## API

| Ruta | |
|---|---|
| `GET /api/coach/today?tz` | `{stage, mood, bubble, ask, quickReplies[{id,label}], actions[], followUp, planned, runs, injuries[{injuryId,label}], hasProfile, hasPlan}` |
| `POST /api/coach/today` | `{status: done\|skipped\|rest, feeling?, rpe?, pain?{injuryId,label,level}, reason?, notes?, tzOffsetMin}` → `{check, reply, mood, …estado}` |
| `DELETE /api/coach/today?tz` | Borra la respuesta de hoy (para cambiarla). |
| `GET /api/coach/days?limit` | Diario (más reciente primero). |

Lógica pura en `backend/services/coachCompanion.js` (`companionState`, `replyToDaily`, `plannedFor`, `sanitizeAnswer`, `answerSummary`, `dailyContextText`).

## Pendiente

- **Notificaciones push** ("¿Ya entrenaste? Tocaba fondo 18 km") a la hora que elija el usuario. Hoy el coach pregunta cuando abres la app. Para avisar con la app cerrada hace falta `flutter_local_notifications` (y configurar Android). No se agregó porque aquí no se puede compilar el APK para verificarlo.

## Pruebas

- **Backend**: `backend/tests/coachCompanion.test.js` (21 casos: qué toca hoy, cada etapa, memoria, devoluciones, validación, contexto del chat e intención `myDiary`).
- **App**: `app_pasos/test/coach_companion_test.dart` (avatar con cada ánimo y accesorio, estilo guardado, globo con escritura, diario).
