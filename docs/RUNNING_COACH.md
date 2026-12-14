# Coach de maratón y bitácora del running

Cada usuario carga **su** perfil de corredor (lesiones, FC suave propia, marcas, objetivo, ritmos y semana tipo). Cada domingo hace un check-in y el coach le responde en tres líneas: veredicto, qué cambia día a día y una cosa a vigilar. Cada check-in queda guardado y forma la **bitácora del running**.

Menú → **Coach de maratón** (`lib/screens/coach/marathon_coach_screen.dart`).

## Piezas

| Qué | App (Flutter) | Backend |
|---|---|---|
| Hub + bitácora (historial y gráfico de dolor/sueño) | `coach/marathon_coach_screen.dart` | `GET /api/coach/checkins` |
| Perfil de corredor | `coach/runner_profile_screen.dart` | `models/RunnerProfile.js`, `GET/PUT /api/coach/profile`, `utils/runnerProfile.js` |
| Check-in del domingo | `coach/weekly_checkin_screen.dart` | `models/WeeklyCheckin.js`, `services/coachSnapshot.js`, `services/weeklyCoach.js`, `GET/POST /api/coach/weekly` |
| Importar el plan (con el prompt para tu IA o la hoja) | `import/smart_import_screen.dart` (también desde el plan, botón ⬆) | `services/bundleImport.js` + `services/planImport.js`, `POST /api/import` (y `POST /api/plan/import`) |
| Chat | — | `services/chatService.js` (contexto del perfil), intención `weeklyVerdict` en `services/knowledgeBase.js` |

## Perfil (`RunnerProfile`, uno por usuario)

- **Sobre mí**: fecha de nacimiento (se muestra la edad), corre desde (`YYYY-MM`), ciudad, horas de sueño, trabajo físico y presupuesto ajustado.
- **FC**: FC máx y **rango suave personal** (`easyHrMin`–`easyHrMax`) y a partir de qué FC es "rápido" (`fastHr`; si falta, usa `easyHrMax + 5`). En el coach, una sesión que la app llama *tempo* por %FCmáx pero tuvo FC media ≤ tu tope suave cuenta como **suave** (`personalType`). Esto afecta solo al coach, no a las zonas de la pantalla Entrenamiento.
- **Lesiones**: zona, lado, diagnóstico, con qué empeora ("bajadas") y estado (activa / recuperándome / superada). Las que no están superadas piden su dolor 0–10 en el check-in.
- **Marcas**, **objetivo** (carrera, fecha, km, meta mín–máx, prioridad), **ritmos** (suave, maratón, tempo como rango `min:seg`).
- **Mi semana**: qué hago cada día (descanso, suave, calidad, fondo, gym, técnica, cruzado). El plan automático la respeta (`patternFromTemplate`: los días con correr, el día de fondo y el de calidad).
- **Días especiales** (por ejemplo, un fondo de cumpleaños de 24K un viernes), **aprendizajes**, **nutrición** (g de carbohidrato por hora) y **reglas**: trail hasta tal fecha, asfalto desde tal fecha, fondos temprano en verano.

## Check-in del domingo

La pantalla muestra lo que la app ya sabe de la semana (`buildSnapshot`):

1. **Entrenamiento**: ACWR, CTL/ATL/TSB, VDOT con la predicción y la recomendación de la app.
2. **Sesiones**: tipo, km, ritmo, FC, RPE y sensación.
3. **Mi progreso**: riesgo de lesión, que solo mira las carreras de la app. Si no coincide con Entrenamiento, manda Entrenamiento.
4. **Km hechos frente al plan** y los km de cada zapatilla.

Lo que pone el usuario: dolor por lesión (0–10, si cambia la pisada, cuántos días lleva), sueño promedio, fiebre o síntomas bajo el cuello, carreras o eventos de la semana que viene y notas.

### Cómo decide (`services/weeklyCoach.js`)

Las reglas se aplican por prioridad. Gana la primera que se cumple:

| Veredicto | Cuándo |
|---|---|
| 🤒 NO ENTRENAR | fiebre o síntomas bajo el cuello |
| 🛑 PARAR | dolor ≥ 4, o cambia la pisada, o dura > 3 días → fisio |
| ⬇️ BAJAR (~25 %) | ACWR > 1,5 o TSB < −30 o riesgo alto (si Entrenamiento también marca carga) |
| ⏸️ MANTENER | ACWR 1,3–1,5 o TSB < −20 |
| ✅ SEGUIR | ACWR 0,8–1,3 y TSB ≥ −20 |

Además:

- **Una semana perdida no se recupera**: al mantener, el tope de la semana siguiente es lo hecho.
- **Zapatillas**: a 600 km avisa, a 800 km obliga a cambiarlas antes del fondo.
- **El VDOT es solo referencia.**
- **Trail**: solo hasta `trailUntil`; desde `asphaltFrom` las carreras de trail se saltan.
- **Carreras de la semana que viene**: si son largas (≥ 60 % del fondo) pasan a ser el fondo y el domingo queda de descanso; si son cortas reemplazan la calidad. Si una lesión empeora en bajadas: "camina las bajadas".
- **Días especiales**: se respetan y ajustan el fondo de esa semana.
- **No inventa números**: si falta un dato, lo dice y trabaja con lo que hay.

Respuesta (`formatReply`), breve:

```
1. MANTENER: Ana, ACWR 1,38 (1,3–1,5): mantienes el volumen, no subes.

2. Cambios de la semana:
Ninguno. Sigue la hoja tal cual.

3. Vigila: Rodilla en 2/10: si llega a 4, te cambia la pisada o dura más de 3 días, paras.
```

La respuesta se puede copiar o compartir. Además se guarda en el check-in, y el chat la devuelve cuando el usuario pregunta "¿cómo voy esta semana?".

## Importar la hoja del plan

Se seleccionan las filas en Google Sheets, Excel o similar (fecha, sesión, km), se copian y se pegan. `parsePlanTable` acepta:

- separadores: tabulador, `;`, `|` o `,`;
- fechas: `2027-01-04`, `4/1/2027` o `4 ene` (el año avanza solo).

Gym y descanso se ignoran, y las filas del mismo día se juntan. El tipo de sesión se deduce por palabras: carrera, fondo, calidad/series, tempo, técnica, regenerativo y suave. Primero se muestra una vista previa con las filas que no se usaron. Al guardar, ese plan (`source: 'imported'`) reemplaza al automático y es el que usan el coach, el "¿qué me toca hoy?" y la bitácora del plan.

## Privacidad

El perfil y los check-ins son del usuario (`user` en cada documento). No se exportan al data lake. En el chat, solo entran como contexto de su propia conversación.

## Pruebas

- **Backend**: `backend/tests/weeklyCoach.test.js` cubre todas las reglas, eventos, días especiales, la importación, la semana tipo y la limpieza de datos.
- **App**: `app_pasos/test/coach_test.dart` cubre los helpers, `normalizeProfile`, `GoalHeader`, el gráfico de la bitácora y la tarjeta de respuesta.
- Los tests usan un corredor ficticio.
