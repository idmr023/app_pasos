# Peso y medidas (Sprint 8, fase 5a)

Perfil → Actividad → **Peso y medidas** (`lib/screens/body/body_screen.dart`).

## Qué hace

- **Registro por día**: peso, grasa corporal (%) y medidas opcionales
  (cintura, cadera, pecho, brazo, muslo) + nota. Uno por fecha local:
  registrar de nuevo el mismo día lo reemplaza. Hasta 2 años atrás, nunca a
  futuro.
- **Tendencia**: media móvil exponencial (α = 0,1 por día, estilo "Hacker's
  Diet"); con días sin pesaje se aplica el decaimiento de esos días
  (α = 1 − 0,9^días). La gráfica muestra cada pesaje como punto, la tendencia
  como línea y el objetivo como línea punteada. Rangos 1/3/6/12 meses.
- **Resumen**: tendencia, último pesaje, cambio a 7 y 30 días, ritmo en
  kg/semana (pendiente de la tendencia en 28 días; necesita ≥ 3 pesajes que
  abarquen ≥ 7 días) e IMC (altura en `User.height`).
- **Objetivo**: peso y fecha opcional. Muestra cuánto falta, % de avance
  (desde la tendencia al fijarlo, `goalStartKg`), fecha estimada al ritmo
  actual (null si va en contra, es < 0,05 kg/sem o tardaría > 2 años) y el
  ritmo que haría falta para la fecha.
- **Avisos**: bajar > 1 % del peso por semana (pierde músculo y
  rendimiento), subir > 0,5 kg/semana, o una fecha que exigiría > 1 %/semana.
- **Medidas**: último valor y cambio contra ~30 días antes (o el primero).
- El último peso se copia a `User.weight` (lo usan el Coach IA y el perfil).

## Coach (opt-in)

Interruptor **Compartir con mis coaches** (`BodyProfile.shareWithCoach`,
apagado por defecto). Si está encendido, el detalle del atleta en el Panel
del coach (`GET /api/clubs/:id/groups/:gid/athletes/:uid`) trae `body`:
perfil sin datos de cuenta, resumen y 90 días de registros **sin notas**. Si
no, `body: null` y el panel no muestra la sección.

## API

| Endpoint | Qué hace |
|---|---|
| `GET /api/body?days=180&tz` | `{today, from, profile, summary, entries}` (entries con `trend`; days 7–730) |
| `PUT /api/body/profile?tz` `{heightCm?, goalWeightKg?, goalDate?, shareWithCoach?}` | `goalWeightKg: null` quita el objetivo; responde como el GET |
| `POST /api/body/entries?tz` `{date?, weightKg?, bodyFatPct?, waistCm?, hipCm?, chestCm?, armCm?, thighCm?, note?}` | Crea o reemplaza el día (201/200 + `replaced`); responde como el GET |
| `DELETE /api/body/entries/:date` | Borra el registro de ese día |

Modelos: `BodyEntry` (`{user, date}` único), `BodyProfile` (`{user}` único).
Lógica pura en `backend/utils/bodyStats.js`; lectura en
`backend/services/bodyLog.js`. Tests: `backend/tests/bodyStats.test.js`,
`app_pasos/test/body_format_test.dart`.
