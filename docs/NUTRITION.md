# Nutrición (Sprint 9, fase 5b)

Perfil → Actividad → **Nutrición** (`lib/screens/nutrition/nutrition_screen.dart`).

## Día a día

- **Tipo de día** según la sesión del plan activo: descanso, suave
  (easy/technique/recovery), calidad (tempo/intervals/quality), fondo, carga
  de carbohidratos (los 2 días antes de una carrera ≥ 21 km) o día de carrera.
- **Objetivos** por kg de peso (`User.weight`, que viene de Peso y medidas):
  carbohidratos descanso 3–5, suave 5–7, calidad 6–8, fondo 7–10, carga
  8–10 g/kg; proteína 1,4–1,8 g/kg (objetivo 1,6); grasa ~1 g/kg (0,7 en
  carga); energía = suma de macros. Agua: 35 ml/kg + 10 ml por minuto de
  carrera previsto (km de la sesión × ritmo medio de las últimas 10 carreras
  de 30 días, o 6:30/km). Sin peso no hay objetivos: la app pide registrarlo.
- **Tu plan**: las comidas del plan de comidas para ese tipo de día (si falta,
  el tipo más parecido). Se marcan como comidas (`fromPlan`) y suman.
- **Otras comidas**: texto + momento + kcal/macros opcionales. Las que no
  traen números no suman (se avisa cuántas).
- **Agua**: +250 / +500 / −250 ml (suma atómica en el servidor, 0–10 L).
- Se puede ir a días anteriores y hasta 7 días adelante.

## Plan de comidas con el prompt

Mismo flujo que la importación (`/api/import`): la parte `nutrition` del
prompt pide `days` por tipo de día (`rest`, `easy`, `hard`, `long`,
`carbLoad`, `race`; acepta alias en español: descanso, suave, calidad, fondo,
carga, carrera), cada comida con `meal`, `time`, `food`, `kcal`, `carbsG`,
`proteinG`, `fatG`, más `gel` (`name`, `carbsG`) y `notes`. Va en el prompt
completo y solo con `?only=nutrition` (botón ✨ de la pantalla). Importar
reemplaza el plan de comidas anterior.

## Plan de comidas del coach

Un coach del grupo de entrenamiento puede planificar el plan de comidas de
su atleta (`source: 'coach'`); el atleta lo ve aquí con el nombre del coach
(`planCoach` y `planNotes` en `GET /day`). Ver `docs/PANEL.md`.

Aviso legal: debajo del nombre del coach el atleta lee que el plan lo escribió
su coach y que no es consejo médico; el coach lee un aviso equivalente en el
diálogo donde lo guarda. La política de privacidad (`web_public/privacidad.html`,
sección 4) dice lo mismo. No quitar esos textos.

## Plan de carrera

`RaceFuelScreen` (bandera en la barra, o la tarjeta que aparece en Nutrición
cuando la carrera del plan está a ≤ 14 días). Por defecto: distancia del plan,
tiempo = distancia × ritmo medio (marcado como estimado) y gramos del gel del
plan (25 si no hay). Calcula:

- **Carga** si dura ≥ 90 min: 2 días, 8–10 g/kg/día, con las fechas.
- **Desayuno** 3 h antes, 1–4 g/kg (se sugiere 2 g/kg).
- **Durante**: < 60 min nada; 60–150 min 45 g/h; > 150 min 75 g/h. Geles
  cada `60 / (g/h ÷ g del gel)` min (mín. 15), el primero entre 20 y 45 min,
  hasta 10 min antes del final, con su minuto y km.
- **Líquidos** 500 ml/h (400–800) y sodio si pasa de 2 h.
- **Recuperación** en la primera hora: 1,2 g/kg de carbohidratos + 0,3 g/kg
  de proteína.

## API

| Endpoint | Qué hace |
|---|---|
| `GET /api/nutrition/day?date&tz` | `{date, kind, kindLabel, session, weightKg, targets, template, hasPlan, gel, log, totals, race}` |
| `PUT /api/nutrition/days/:date` `{meals?, waterMl?, note?}` | Reemplaza esas partes del día (≤ 20 comidas; hasta 7 días adelante) |
| `POST /api/nutrition/days/:date/water` `{ml}` | Suma o resta agua (±2000 ml por toque) |
| `GET /api/nutrition/race?distanceKm&targetMin&gelCarbsG&tz` | Plan de carrera (por defecto, la del plan activo) |
| `GET/PUT/DELETE /api/nutrition/plan` | Plan de comidas (`PUT` con el mismo formato que la parte `nutrition`) |

Modelos: `NutritionPlan` (`{user}` único), `NutritionDay` (`{user, date}`
único). Lógica pura en `backend/utils/nutritionStats.js`. Tests:
`backend/tests/nutritionStats.test.js`, `app_pasos/test/nutrition_format_test.dart`.
