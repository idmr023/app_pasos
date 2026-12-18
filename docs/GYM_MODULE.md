# Módulo Gimnasio

## Visión General

El módulo de gimnasio es independiente del sistema de pasos. Permite crear rutinas de ejercicios, ejecutarlas con un cronómetro real (basado en `DateTime.now()`) y llevar un registro de la racha semanal de entrenamiento.

---

## Modelos Backend

### Exercise (`backend/models/Exercise.js`)

```javascript
{
  name:        String,      // "Flexiones de Brazos"
  category:    String,      // "warmup" | "strength" | "cardio" | "flexibility"
  imageUrl:    String,      // URL pública del GIF del ejercicio
  defaultSets: Number,      // 3
  defaultReps: String,      // "12" o "30s"
  restTime:    Number,      // segundos de descanso (60)
  description: String       // texto breve de cómo se hace
}
```

Hay **1,327+ ejercicios** sincronizados desde la **WorkoutX API** (`api.workoutxapp.com/v1`) con GIFs animados, más **322 ejercicios predefinidos en español** del seed.
- Seed local: `npm run seed`
- Sync desde WorkoutX: `npm run sync-exercises` (manual, no se ejecuta automáticamente)

### Routine (`backend/models/Routine.js`)

```javascript
{
  user:      ObjectId,       // dueño de la rutina
  name:      String,         // "Full Body", "Push Pull", etc.
  exercises: [{
    exercise: ObjectId,      // ref a Exercise
    sets:     Number,        // 3
    reps:     String,        // "10" o "30s"
    restTime: Number,        // segundos
    order:    Number,        // posición en la rutina
    repsMin:  Number,        // rango para la progresión (null → se deriva de reps)
    repsMax:  Number,        // con rango, reps se guarda también como "6-10"
    incrementKg: Number      // salto de peso (default 2.5)
  }],
  isWarmup:  Boolean         // true = aparece en sección calentamiento
}
```

### Workout (`backend/models/Workout.js`)

```javascript
{
  user:      ObjectId,
  routine:   ObjectId,       // null si fue workout libre
  routineName: String,
  date:      Date,
  duration:  Number,         // segundos totales
  exercises: [{
    exercise:      ObjectId,
    exerciseName:  String,
    setsCompleted: Number,   // con setLogs, lo calcula el servidor
    repsCompleted: String,
    weightKg:      Number,   // peso máximo de las series de trabajo (PR y logros)
    setLogs: [{ weightKg, reps, seconds, rir, type }]  // series reales (opcional)
    // type: 'normal' | 'warmup' | 'drop' | 'failure' (backend/utils/workoutSets.js ↔ SetType en lib/models/workout.dart)
  }]
}
```

### ExerciseProgress (`backend/models/ExerciseProgress.js`)

Estado de progresión por usuario y ejercicio. Índice único `{ user: 1, exercise: 1 }`.

```javascript
{
  user, exercise, exerciseName,
  currentWeightKg,   // peso base; 0 = sin calibrar
  previousWeightKg,  // para volver atrás (R5)
  currentSeconds,    // ejercicios por tiempo
  unit: 'kg' | 'lb', // solo visualización, se recuerda por ejercicio
  loadNote,          // "por lado", "por mancuerna"...
  note,              // nota fija del usuario (≤ 500), sale en cada entrenamiento
  lastSets: [{ weightKg, reps, seconds, type }],  // última sesión tal cual (columna "Anterior")
  status: 'calibrating' | 'progressing' | 'bridge',
  bridgeTargetKg, bridgeHeavySets, stallCount,
  lastSession: { date, weightKg, reps: [Number] },
  next: { action, weightKg, targetReps, heavySets, baseWeightKg, targetSeconds, message }
}
```

---

## Endpoints API

| Método | Endpoint | Descripción |
|---|---|---|
| GET | `/api/gym/exercises?category=` | Lista de ejercicios (filtro opcional) |
| GET | `/api/gym/exercises/:id` | Detalle de ejercicio |
| POST | `/api/gym/routines` | Crear rutina |
| GET | `/api/gym/routines?isWarmup=` | Mis rutinas |
| GET | `/api/gym/routines/:id` | Detalle de rutina |
| PUT | `/api/gym/routines/:id` | Editar rutina |
| DELETE | `/api/gym/routines/:id` | Eliminar rutina |
| POST | `/api/gym/workouts` | Registrar sesión. Acepta `routineId` y por ejercicio `setLogs` (con `type`) + `prescription`; responde `progression[]` y `summary` (`volumeKg`, `sets`, `duration`, `newRecords[]`, `previous` = sesión anterior de la misma rutina) |
| GET | `/api/gym/progress?exerciseIds=a,b` | Estado y sugerencia vigente por ejercicio |
| PUT | `/api/gym/progress/:exerciseId` | Ajuste manual: `currentWeightKg` (reinicia puente y estancamiento), `unit`, `loadNote`, `note` |
| GET | `/api/gym/streak` | Racha de semanas |
| GET | `/api/gym/workouts?limit=` | Historial de entrenamientos |

---

## Progresión de carga (doble progresión)

Motor puro en `backend/services/progressionService.js` (`computeNext(prescription, state, session)`), tests en `backend/tests/progressionService.test.js` (`npm test`). Corre en `POST /workouts` tras guardar; un fallo del motor no impide guardar el workout. La prescripción sale de `exercises[].prescription` (lo usado hoy), si no de la rutina (`routineId`), si no de `setLogs`/`repsCompleted`. Versiones antiguas sin `setLogs`: sesión aproximada solo si `repsCompleted` es numérico y hay peso.

| # | Regla |
|---|---|
| R1 | Base: sin calibrar, la base es la serie con 2-3 reps en reserva (`rir`) o el mayor peso que llegó a `repsMin`. Si no se puede, sugiere un escalón menos (`calibrate`). |
| R2 | Rango `repsMin`-`repsMax` por ejercicio (o derivado de `reps`: `"10"` → 10-10). |
| R3 | Todas las series ≥ `repsMax` → peso + incremento, objetivo vuelve a `repsMin`. |
| R4 | Si no → mismo peso, objetivo = la serie más baja + 1. |
| R5 | Primera serie < `max(5, repsMin - 2)` → volver al peso anterior. |
| R6 | Salto > 20 % → puente: 1 serie pesada; +1 cada vez que la última pesada llega a la tolerancia; con todas pesadas el peso nuevo es la base. |
| R7 | 2 sesiones seguidas, mismo peso, sin sumar reps totales → bajar 10 % (redondeado) y volver a subir. |
| R8 | Por tiempo (`"45s"`): todas las series completas → +5 s. |
| R9 | Siempre en kg; `unit` es solo visualización. |
| R10 | La progresión va por `exerciseId` (cada máquina = un ejercicio). |

Acciones: `calibrate`, `increase`, `hold`, `bridge`, `decrease`, `deload`. Todo peso se redondea al incremento. Si el usuario usa otro peso del sugerido, manda lo que hizo de verdad.

Flutter: `WorkoutScreen` carga `GET /progress` al abrir, precarga el peso por serie (en puente, las primeras `heavySets` con el peso nuevo), muestra el objetivo y el incremento bajo cada ejercicio, registra reps por serie (el objetivo como sugerencia), pregunta reps en reserva mientras calibra y `WorkoutSummaryScreen` muestra "Próxima sesión" al terminar. El rango y el incremento se editan en `RoutineBuilderScreen`; la base se ajusta en `ExerciseDetailSheet` ("Tu progresión").

---

## Racha Semanal (Streak)

Se calcula así:
1. Se obtienen todos los `Workout` del usuario ordenados por fecha descendente
2. Se calcula el inicio de la semana actual (lunes)
3. Se verifica si hay un workout en la semana actual
4. Se retrocede semana por semana hasta encontrar una sin workout
5. Cada semana con al menos un workout suma 1 a la racha

Endpoint: `GET /api/gym/streak`

Respuesta:
```json
{
  "streak": 5,
  "currentWeekChecked": true,
  "weekStart": "2026-07-13T00:00:00.000Z"
}
```

---

## Temporizador Real (WorkoutTimer)

### Problema que resuelve

Muchas apps de fitness tienen temporizadores imprecisos porque cuentan "ticks" de `Timer.periodic`, que se atrasan cuando el celular está bloqueado o la app en background.

### Solución implementada

```dart
// 1. Registrar el momento exacto en que empieza
_startTime = DateTime.now();

// 2. Timer.periodic SOLO para refrescar la UI (cada 100ms)
_timer = Timer.periodic(Duration(milliseconds: 100), (_) {
  // 3. Calcular tiempo REAL transcurrido
  final elapsed = DateTime.now().difference(_startTime).inSeconds;
  final remaining = max(0, widget.totalSeconds - elapsed);
  // 4. Mostrar remaining en UI
});
```

Esto asegura que aunque el `Timer.periodic` se atrase (lo cual pasa en background), el tiempo mostrado siempre es correcto porque se calcula contra `DateTime.now()`.

### Funcionalidades del timer

- **Play/Pause**: detiene el cálculo elapsed
- **Skip**: salta al siguiente ejercicio/descanso
- **Alarma**: suena un beep al terminar (usando `audioplayers`)
- **Auto-descanso**: al completar un ejercicio, inicia automáticamente el timer de descanso

### Wakelock

```dart
// En WorkoutScreen.initState:
WakelockPlus.enable();   // Mantiene pantalla encendida

// En WorkoutScreen.dispose:
WakelockPlus.disable();  // Libera cuando se sale
```

### Cuenta atrás de ejercicios por tiempo

Un ejercicio es por tiempo si sus `reps` son segundos (`"45s"`, `RoutineExercise.isTimed`): plancha, isométricos. En el modo guiado el botón principal es **Iniciar N s** (y «Hecho» para marcar a mano); en «Ver todo», el icono de reloj de la fila. `_startHold` da 5 s de preparación («PREPÁRATE») y luego cuenta la serie («AGUANTA») contra `DateTime.now()`, así sigue bien con el celular bloqueado. Al terminar suena el pitido, se anotan los segundos y la serie se marca sola (arranca el descanso). «Solté antes» anota lo aguantado; «Cancelar» o Atrás no marcan nada.

### Calculadora de discos en kg y lb

`lib/utils/plate_calculator.dart` es neutral en la unidad: discos `kStandardPlatesKg` (25, 20, 15, 10, 5, 2,5; sin el de 1,25) con barras de 20/15/10 kg, o `kStandardPlatesLb` (45, 35, 25, 10, 5, 2,5) con barras de 45/35/15 lb. La hoja (`showPlateCalculator(context, kg, unit:)`) abre en la unidad del ejercicio y tiene un selector kg/lb que convierte el peso escrito.

### No perder el entrenamiento en segundo plano

Android puede cerrar la app si el usuario cambia de ventana unos minutos; antes se perdían series, pesos y reloj. Ahora `WorkoutScreen` guarda su estado en disco (`lib/services/workout_draft.dart`, SharedPreferences `workout_draft_v1`) cada vez que cambia (se revisa cada 500 ms y al pasar a segundo plano). Al abrir la app, `MainShell._resumeWorkout` reabre el entrenamiento con sus series, pesos, descanso en curso y reloj (se guarda la hora de inicio, no un `Stopwatch`). El borrador se borra al guardar el entrenamiento, al salir sin guardar, al cerrar sesión y si tiene más de 12 h. Tests: `test/workout_draft_test.dart`.

### Voz y pitidos sin cortar la música

La voz (`TtsService`, `speak(focus: true)`) y los pitidos (`lib/services/audio_ducking.dart`, `useDucking(player)`) piden el foco de audio transitorio «may duck»: la música de otras apps baja de volumen y vuelve sola. Antes el pitido de `audioplayers` pedía el foco permanente y Spotify/YouTube Music quedaban en pausa. Todo `AudioPlayer` nuevo que suene durante un entrenamiento debe pasar por `useDucking`.

---

## Importar / exportar rutinas en CSV

Botón «⇅ Importar» junto a «GIMNASIO» → **importar con tu IA** (copias un prompt, pegas la
respuesta; trae gym + plan de carrera + series en un solo pegado, ver `docs/PANEL.md` fase 4),
importar un .csv, exportar mis rutinas o descargar la plantilla
(`lib/screens/gym/routine_import_screen.dart`; el formato queda tras «Ver formato»). La lógica de
vista previa y guardado está en `backend/services/routineImport.js` (la usan
`POST /api/gym/routines/import` y `POST /api/import`).

**Formato** (`backend/services/routineCsv.js`): una fila por ejercicio. Columnas reconocidas por
encabezado (en español o inglés): `Rutina`, `Ejercicio`/`Nombre`, `Series`, `Repeticiones`,
`Peso`, `Descanso`, `Notas`. Separador `;`, `,`, tab o `|` (se detecta); sin encabezado se toma
`Nombre, Repeticiones, Peso, Series, Descanso`. También vale texto pegado
«Sentadilla - 4x8 - 60 kg». Las rutinas se separan con la columna `Rutina` o con líneas
`# Pierna` / `Rutina: Pierna`.

- Repeticiones: `10`, `8-12` (→ `repsMin/repsMax`), `4x10` (series × reps), `45s`, `al fallo`.
- Peso: `60`, `60 kg`, `135 lb` (→ kg), `corporal` (0 kg), `20 c/lado` (nota «por lado»),
  `12 c/u` («por mancuerna»).
- Máx. 200 KB, 20 rutinas, 50 ejercicios por rutina, 300 filas.

**Búsqueda del ejercicio**: el nombre se traduce con un diccionario español→inglés de gym
(`ES_EN`, más equivalencias como press militar ↔ overhead press) y se compara con el catálogo
con imagen (coeficiente de Dice por palabras; bonus si coinciden todas). Confianza `high`
(≥ 0,7), `low` (≥ 0,45, se muestra «¿Es este?») o `none`. Lo que no se encuentra se guarda con
el nombre del usuario y id `custom_<nombre>` (sin imagen; el entrenamiento lo admite).

| Método | Ruta | Descripción |
|---|---|---|
| GET | `/api/gym/routines/template` | `{csv, filename}` de ejemplo |
| GET | `/api/gym/routines/export?ids=a,b` | `{csv, filename, count}`; todas si no hay ids; incluye el peso actual (`ExerciseProgress`) |
| POST | `/api/gym/routines/import` | `{text, defaultName?, defaultUnit?: kg\|lb, preview?, choices?}`; `choices["ri:fila"]` = `{exerciseId, exerciseName}` \| `{custom: true}` \| `{skip: true}`. Con `preview` devuelve filas con `exercise {id, name, imageUrl}`, `confidence` y `suggestions`; sin él crea las rutinas («Nombre (2)» si ya existe) y deja el peso en la progresión de carga |

La app siempre previsualiza antes de guardar: el usuario puede cambiar el ejercicio
(sugerencias + búsqueda en el catálogo), dejarlo sin imagen u omitir la fila.

---

## Entrenamiento (flujo)

Gimnasio → tocar rutina → `RoutineDetailScreen` → "Iniciar entrenamiento" → `WorkoutScreen` → "Terminar" → `WorkoutSummaryScreen`.

- **Modo guiado (por defecto)**: un ejercicio por página (`PageView`, se desliza): animación/imagen y "Cómo se hace" de la ficha (`GymProvider.loadExerciseDetails` → `GET /exercises/:id`, también ids de Mongo del seed), la serie actual en grande con − / + (paso = incremento del ejercicio, 5 lb en libras; tocar la cifra la escribe), "Antes 60×8" (tocar copia), cuadros de series (tocar elige, + añade) y botón **Hecho**. Descanso a pantalla completa con círculo, −15/+15, Saltar y **Lo que viene**. Al terminar las series del ejercicio pasa solo al siguiente al acabar el descanso. Voz (TTS, se silencia arriba) anuncia ejercicio, serie, peso y reps. "Ver todo" alterna con la tabla.

- **Tabla por ejercicio**: Serie · Anterior · kg · Reps (Seg si es por tiempo) · ✓. Los campos vacíos usan lo que muestran (anterior u objetivo). Tocar "Anterior" copia esos valores. Al marcar, la serie siguiente sin peso hereda el peso.
- **Tipos de serie** (tocar el número): normal, calentamiento (C), drop set (D), al fallo (F). Calentamiento no cuenta para volumen, récords ni progresión; drop set suma volumen pero no va al motor ni a récords; al fallo es de trabajo.
- **Descanso automático**: al marcar ✓ arranca con el `restTime` del ejercicio (−15/+15 s, Saltar; vibración y beep al terminar). No arranca antes de un drop set ni al terminar todo.
- **Nota fija** por ejercicio: se guarda al salir del campo y al terminar (`PUT /progress/:id {note}`), sale en el detalle y en cada entrenamiento.
- **Calibración**: sin peso base, tras cada serie con peso pregunta las reps en reserva y ajusta la siguiente.
- Si guardar falla, el entrenamiento sigue abierto para reintentar (no se pierde nada). Salir con series marcadas pide confirmación.
- Tests: `test/workout_screen_test.dart`, `test/plate_calculator_test.dart`, `backend/tests/workoutSets.test.js`.

## Calentamientos

Catálogo local en `lib/data/warmups.dart` (sin servidor, funciona sin datos): por zona del cuerpo
(**Brazos y hombros**, **Piernas**, **Cuerpo completo**) y por deporte (**Antes de correr**, **Antes de nadar**
—en seco y luego 200 m suaves—, **Antes de la bici** —en seco y pedaleo progresivo—). Cada movimiento va por
tiempo (`seconds`) o por repeticiones (`reps`, `perSide`); sin ninguno se marca a mano (`detail`).

- `WarmupsScreen` (Gimnasio → "Calentamientos") lista ambos grupos con la duración aproximada.
- `WarmupPlayerScreen`: primero la lista de movimientos y "Empezar"; luego uno por uno con la explicación,
  cuenta atrás por reloj (`DateTime`, avanza sola; pausa, anterior, saltar) o "Hecho", **Lo que viene**, voz
  (TTS, se silencia) y pantalla encendida. Devuelve `true` al terminar.
- `RoutineDetailScreen` sugiere uno según los nombres de los ejercicios (`suggestWarmupFor`: piernas, tren
  superior o cuerpo completo si hay mezcla) con "Calentar primero"; al terminar abre el entrenamiento.
- El detalle de una rutina de correr/trail/bici/natación ofrece el del deporte (`warmupForSport`; trail = correr).
- Tests: `test/warmups_test.dart`.

## Pantallas Flutter del Módulo Gym

| Archivo | Widget | Descripción |
|---|---|---|
| `lib/screens/gym/gym_screen.dart` | GymScreen | Tab principal: racha, acciones (nueva rutina, ejercicios, calentamientos), lista rutinas |
| `lib/screens/gym/exercise_library_screen.dart` | ExerciseLibraryScreen | Grid ejercicios con filtros, modo selección |
| `lib/screens/gym/routine_builder_screen.dart` | RoutineBuilderScreen | Crear/editar rutina, elegir ejercicios, configurar |
| `lib/screens/gym/routine_detail_screen.dart` | RoutineDetailScreen | Al tocar una rutina: ejercicios con "Hoy", "Última vez" y nota; editar y eliminar arriba a la derecha; "Iniciar entrenamiento" |
| `lib/screens/gym/workout_screen.dart` | WorkoutScreen | Entrenamiento en lista: por ejercicio, tabla Serie · Anterior · kg · Reps · ✓, objetivo e incremento, nota fija, tipos de serie, añadir/eliminar series, calculadora de discos, descanso automático |
| `lib/screens/gym/warmup_player_screen.dart` | WarmupsScreen, WarmupPlayerScreen | Calentamientos por zona y por deporte, guiados con temporizador y voz |
| `lib/screens/gym/workout_summary_screen.dart` | WorkoutSummaryScreen | Resumen: duración, volumen, series, récords, contra la sesión anterior, próxima sesión, compartir |
| `lib/widgets/plate_calculator_sheet.dart` + `lib/utils/plate_calculator.dart` | PlateCalculatorSheet | Discos por lado (barra 20/15/10 kg) |
| `lib/screens/gym/routine_import_screen.dart` | RoutineImportScreen | Importar CSV con vista previa e imágenes; exportar y plantilla |
| `lib/widgets/workout_timer.dart` | WorkoutTimer | Widget reutilizable de cronómetro |

---

## Paquetes Flutter Nuevos

| Paquete | Propósito |
|---|---|
| `wakelock_plus` | Mantener pantalla encendida durante el workout |
| `audioplayers` | Reproducir sonido de alarma al terminar timer |
