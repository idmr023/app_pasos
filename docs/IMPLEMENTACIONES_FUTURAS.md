# Implementaciones futuras

Ideas de producto para que la app sea **la mejor compañera de Strava/Garmin**
para el corredor (gratis) y un **sistema de calidad a buen precio** para el
coach. La estrategia y los precios están en
[`PLAN_NEGOCIO.md`](PLAN_NEGOCIO.md).

Cada idea indica qué ya existe y qué falta, para construir encima de lo hecho
y no desde cero. Al final hay una tabla de prioridades.

---

## A. Diseño como diferencial

**Objetivo:** que lo que el corredor comparte se vea **muy distinto y mejor**
que la típica tarjeta plana con mapa y tres números. Si cada historia en
Instagram hace que alguien pregunte "¿con qué app hiciste eso?", tenemos un
canal de crecimiento gratis.

**Regla de diseño:** la app sigue con su estilo duro y minimalista
(`docs/DESIGN.md`). Los **diseños para compartir** pueden tener un lenguaje
propio, más expresivo (degradados, texturas, tipografía grande), porque son
la vitrina. Todos llevan una marca discreta ("HybridPace") en una esquina.

### Lo que ya existe

| Pieza | Dónde |
|---|---|
| Vista 3D con relieve real + satélite, cámara de seguimiento | `Route3DScreen`, `docs/ROUTE_3D.md` |
| Historia 9:16 y sticker transparente desde el 3D | `Route3DScreen` (exportar) |
| Video 3D vertical para Reels (.mp4) | `public/track.html` (`recordVideo`) |
| Portadas de rutas (Estudio, antes Share Aura) y editor de portada | `screens/share_aura/` |
| Tarjeta de imagen de una ruta | `screens/routes/route_image_card_screen.dart` |
| Medalla de récord personal + celebración | `services/medal_image.dart`, `record_celebration.dart` |
| Recap de ánimos del público en vivo | `docs/LIVE_CHEERS.md` |

### A1. Estudio de diseño (una sola pantalla para crear y compartir)

> **Estado (dic. 2026):** primera parte hecha **dentro del generador de
> portadas existente** (`CoverEditorScreen`), sin pantalla nueva: las 4
> plantillas de A-1 (Línea de arte, Ritmo en color, Sticker de datos, Ánimos)
> como `TemplateType` en `lib/widgets/aura_share_templates.dart`, formatos
> 9:16 / 4:5 / 1:1, sticker transparente y "Ocultar inicio y fin" activo por
> defecto. Falta: abrir el generador desde sesiones de gym y logros, y llevar
> las portadas clásicas a 4:5 y 1:1.

Hoy las opciones de compartir están repartidas en varias pantallas. Un
**"Estudio"** que se abre desde cualquier carrera, sesión de gym o logro:

- Arriba, la vista previa a tamaño real; abajo, un carrusel de plantillas.
- Formatos: **historia 9:16**, **post 4:5**, **cuadrado 1:1** y **sticker
  transparente** (para poner encima de una foto propia).
- Controles simples: estilo de color, qué datos mostrar (distancia, tiempo,
  ritmo, desnivel, FC, ánimos recibidos), foto de fondo propia.
- Botones: **Compartir** (Instagram/WhatsApp vía `share_plus`), **Guardar en
  galería**, **Copiar** (web).
- Técnica: cada plantilla es un widget dentro de un `RepaintBoundary` →
  `toImage(pixelRatio: 3)` → PNG en alta resolución. En web, descarga con
  `XFile.fromData`. Las plantillas viven en `lib/share/templates/` con una
  interfaz común (`ShareTemplate { id, name, formats, build(data) }`) para
  agregar nuevas sin tocar la pantalla.

### A2. Plantillas de carrera (el corazón del diferencial)

| Plantilla | Idea visual |
|---|---|
| **Línea de arte** | Solo el trazado de la ruta, grueso, sobre un color liso o degradado. La ruta como logotipo. Debajo, los datos en tipografía grande. |
| **Ritmo en color** | El trazado pintado por ritmo (lento → rápido) con una leyenda mínima. Ya calculamos el ritmo por km en `run_analysis.dart`. |
| **Relieve 3D** | Captura del 3D con el ángulo más bonito (cámara automática a 45°), con el perfil de elevación abajo. |
| **Póster de carrera** | Estilo póster de evento: nombre de la carrera, fecha, ciudad, tiempo oficial, puesto, mapa estilizado. Ideal para carreras de eventos (los resultados ya existen). |
| **Parciales** | Barras verticales de cada km (la más rápida resaltada), tipo ecualizador. |
| **Sticker de datos** | PNG transparente con distancia/tiempo/ritmo para pegar sobre una foto propia. |
| **Ánimos del público** | La carrera + "Te animaron 23 personas 🔥" con los emojis recibidos. Nadie más tiene esto. |
| **Fantasma** | Tú vs. tu carrera anterior en la misma ruta (la comparación ya existe en el panel). |

### A3. Resúmenes automáticos ("tu mes", "tu año")

- **Resumen mensual** el día 1: km del mes, mejor carrera, racha, sesiones de
  gym, peso total levantado, récords nuevos, horas entrenadas. Como una serie
  de 4–6 tarjetas deslizables (estilo "stories"), cada una compartible.
- **Resumen anual** en diciembre ("Tu año corriendo"): el gran momento viral.
  Incluye el **mapa de calor personal** (todas las rutas del año superpuestas)
  y el **calendario de constancia** (un cuadrito por día, más intenso cuanto
  más entrenaste).
- Backend: un endpoint que agregue el período (`GET /api/recap?period=2026-12`)
  reutilizando `utils/runStats.js` y los workouts del gym.
- Aviso con notificación local: "Tu resumen de noviembre está listo".

### A4. Diseños del gym (lo que Strava no hace)

- **Tarjeta de sesión de gym**: ejercicios, series × reps × peso, volumen
  total ("levantaste 4 320 kg hoy"), récords del día resaltados.
- **Comparación de progreso**: "Sentadilla: 40 kg en enero → 60 kg hoy" con
  una mini gráfica. El motor de progresión ya guarda el historial.
- **Tarjeta híbrida de la semana**: km corridos + kg levantados + sesiones en
  un solo diseño. Es la identidad de la app.
- **Equivalencias divertidas**: "Esta semana levantaste el peso de un auto 🚗"
  o "corriste de Miraflores a Chorrillos ida y vuelta".

### A5. Logros con diseño de colección

- Medallas por hitos (primer 10K, 100 km en el mes, 12 semanas de racha de
  gym, primera carrera con 50 ánimos…), con diseño propio para cada una.
- Vitrina de medallas en el perfil y tarjeta para compartir cada una.
- Se apoya en `XP_LEVELS.md`, las ligas y el monedero (algunas medallas dan
  pasos de premio).

### A6. Video mejorado

- Llevar el video 3D también a la **app** (hoy es desde el visor web), o un
  botón en la app que abra el visor web ya en modo video.
- Opciones: duración (15 / 30 / 60 s), música libre de derechos, datos
  animados (km que suben, ritmo actual), final con la tarjeta de resumen.

### A7. Póster impreso (opcional, ingreso extra)

- El póster de carrera o el mapa de calor del año en alta resolución (A3/A2)
  para imprimir. Primero como descarga gratis en PDF; luego, alianza con una
  imprenta para pedirlo impreso.

### Criterios de calidad de los diseños

- Se ven bien en **pantalla de celular** (texto mínimo legible a 1080 px de
  ancho, márgenes seguros para los botones de Instagram arriba y abajo).
- Funcionan sin internet una vez que la carrera está cargada.
- Exportan en menos de 2 s en un celular de gama media.
- Respetan la privacidad: opción de **ocultar el inicio y el final de la ruta**
  (zona de casa), activa por defecto.
- Cada plantilla tiene un test de widget que la dibuja sin errores en 9:16 y
  1:1.

### Fases sugeridas

| Fase | Contenido |
|---|---|
| A-1 | Estudio de diseño + 4 plantillas (Línea de arte, Ritmo en color, Sticker de datos, Ánimos) + ocultar inicio/fin |
| A-2 | Tarjetas del gym (sesión, progreso, híbrida semanal) |
| A-3 | Resumen mensual + medallas de colección |
| A-4 | Resumen anual, mapa de calor, calendario de constancia (lanzar en diciembre) |
| A-5 | Póster de evento, video desde la app, póster impreso |

---

## B. Entrenamiento gratis y de calidad

**Objetivo:** que un corredor sin coach tenga un plan **mejor que muchos de
pago**, y que entienda **por qué** hace cada sesión. Debe ser gratis, porque
es lo que hace que la gente se quede y luego quiera un coach de verdad.

### Lo que ya existe

| Pieza | Dónde |
|---|---|
| Plan de carrera generado (con días de gym) y marcado automático | `services/planGenerator.js`, `plan_screen.dart` |
| VDOT, predicciones, carga CTL/ATL/TSB, ACWR, riesgo de lesión | `/api/training/summary`, `utils/runStats.js` |
| Ritmos sugeridos por tipo de sesión | `utils/coachTools.js` |
| Gym con progresión de cargas (doble progresión, puente, descarga) | `services/progressionService.js`, `docs/GYM_MODULE.md` |
| Rutinas de correr por pasos (series, calentamiento) | `/api/run-workouts` |
| Coach compañero en Inicio + check-in semanal con veredicto | `docs/COACH_COMPANION.md`, `docs/RUNNING_COACH.md` |
| Coach de chat que funciona sin IA (base de conocimiento propia) | `docs/COACH_RAG.md` |
| Importación con IA (el usuario trae su plan de ChatGPT/Claude/Gemini) | `/api/import` |

### B1. "Tu día": una sola tarjeta con todo lo de hoy

En Inicio, arriba de todo:

- **Qué toca:** "8 km suaves a 6:05–6:25/km" + "Empuje: press banca 45 kg
  4×8".
- **Por qué:** una línea ("Rodaje suave para recuperar de las series de
  ayer").
- **Ajuste inteligente** según lo que pasó:
  - Ayer pierna pesada y hoy series → "Bajamos las series de 6 a 5 y el ritmo
    5 s/km".
  - Durmió mal o marcó dolor en el check-in → "Hoy mejor suave o descanso".
  - Mucho calor o mala calidad de aire (el clima ya existe) → "Corre antes de
    las 8 am o baja el ritmo 10–15 s/km".
- Botón **Empezar** que abre la carrera guiada o el entrenamiento del gym.
- Técnica: un servicio `dailyPlan` en el backend que junta plan + carga
  reciente (gym y carrera) + check-in + clima y devuelve la tarjeta con los
  ajustes y sus razones. Reglas explícitas y testeables (sin IA obligatoria).

### B2. Plan híbrido de verdad (carrera + fuerza sin interferencia)

- Al generar el plan, el usuario elige días de gym y tipo de rutina (pierna,
  empuje, tirón, cuerpo completo).
- Reglas del generador:
  - Nunca pierna pesada el día antes de series, tempo o tirada larga.
  - Pierna pesada después de la sesión de calidad del día (o al día
    siguiente de un rodaje suave).
  - En las 2 semanas previas a la carrera, el gym baja a mantenimiento (menos
    series, mismo peso).
- **Carga combinada semanal**: sumar la carga de la carrera (TSS/TRIMP) y la
  del gym (volumen × RPE) en un solo indicador con semáforo.

### B3. Test de nivel y zonas personales

- **Test guiado** de 5K, 3K o 30 minutos con la voz del coach que acompaña.
  Al terminar, calcula VDOT, ritmos y zonas de FC y actualiza el plan.
- Re-test sugerido cada 6–8 semanas: "Hagamos tu test, seguro mejoraste".

### B4. Plan que se adapta solo

- Si el corredor falta a sesiones, el plan **se reacomoda** (no acumula
  deuda): mueve la sesión clave y quita relleno.
- Si cumple todo y los ritmos le salen fáciles, propone subir un poco.
- Si se acerca la carrera y va atrasado, sugiere un objetivo realista (la
  predicción ya existe).
- Mensaje semanal en el check-in del domingo con el resumen y los cambios.

### B5. Biblioteca de entrenamientos explicados

- Series, fartlek, tempo, cuestas, progresivos, tirada larga, rodaje
  regenerativo… cada uno con **qué es, para qué sirve, cómo hacerlo y errores
  comunes**, en lenguaje simple.
- Botón "Hacerlo hoy" que lo convierte en una rutina de correr por pasos.
- Contenido en la base de conocimiento del coach (`backend/data/knowledgeBase.js`)
  para que el chat también lo explique.

### B6. Planes para cada nivel

| Plan | Para quién |
|---|---|
| **De 0 a 5K** (caminar/correr) | Principiantes totales; sesiones cortas con voz guía |
| 5K y 10K | Primer objetivo o mejorar marca |
| Media maratón (21K) y maratón (42K) | El objetivo grande del año |
| **Volver de una lesión** | Retorno progresivo y conservador, con aviso de consultar a un profesional |
| **Fuerza para corredores** | Rutinas de gym pensadas para correr mejor y lesionarse menos |
| Mantenimiento | Entre objetivos, para no perder lo ganado |

### B7. Prevención de lesiones y movilidad

- Rutinas cortas (10–15 min) de movilidad, calentamiento dinámico y
  fortalecimiento (glúteo medio, core, pantorrilla, pie), con imagen o video.
- Sugeridas automáticamente cuando el riesgo de lesión sube (ACWR alto) o el
  usuario reporta molestias.
- Siempre con el aviso de que no reemplaza a un profesional de la salud.

### B8. Carrera guiada por voz

- Durante una sesión de series, la voz dice cuándo acelerar, cuándo
  recuperar, el ritmo actual vs. el objetivo y cuántas repeticiones faltan.
- Se apoya en el coach de voz y las rutinas de correr por pasos que ya
  existen.

### B9. Día de carrera

- Plan de la semana previa (descarga), checklist del día anterior (ropa,
  dorsal, geles, hora de llegada), estrategia de ritmo por km según el
  objetivo, y nutrición/hidratación (enlaza con la fase 5 de nutrición).
- Después de la carrera: el **póster de carrera** (A2) y el análisis de
  parciales.

### Fases sugeridas

| Fase | Contenido |
|---|---|
| B-1 | "Tu día" con ajuste por carga de gym/carrera, check-in y clima |
| B-2 | Plan híbrido con reglas anti-interferencia + carga combinada |
| B-3 | Test de nivel guiado + re-test |
| B-4 | Plan que se adapta + biblioteca de entrenamientos |
| B-5 | Planes "0 a 5K", "fuerza para corredores", "volver de lesión", movilidad |
| B-6 | Carrera guiada por voz + día de carrera |

---

## C. Para coaches: calidad a buen precio

### C1. Bandeja "¿a quién atiendo hoy?"

Una lista priorizada en vez de revisar atleta por atleta:

- "María faltó 3 sesiones seguidas" → *Enviar mensaje*.
- "Carlos comentó dolor de rodilla" → *Ver comentario* / *Bajar la carga*.
- "Rosa corrió su rodaje 15 s/km más rápido 3 veces" → *Actualizar ritmos*.
- "Pedro tiene la carrera en 10 días" → *Revisar descarga*.
- "Ana no abre la app hace 7 días" → *Escribir*.

Cada aviso tiene una acción de un toque. Se arma con datos que ya existen
(cumplimiento, comentarios, ritmos, carga). Es lo que más tiempo le ahorra al
coach.

### C2. Marca propia

- Logo y color del coach en los reportes PDF, en la página de registro de su
  grupo y en la vista "Tu coach" del atleta.
- **Link de invitación** propio (`/c/nombre-del-coach`) para que sus alumnos
  se registren y entren directo a su grupo.
- Página pública simple del coach (foto, especialidad, planes que ofrece,
  WhatsApp).

### C3. Calendario arrastrable del grupo

- Vista semanal/mensual tipo calendario: arrastrar una sesión a otro día,
  copiar una semana, aplicar cambios a todo el grupo o a un atleta.
- Avisos de conflicto ("pierna pesada antes de la tirada larga").

### C4. Grupo en vivo

- En salidas grupales y carreras: mapa con todos los atletas del grupo en
  vivo, alerta si alguien se detiene mucho tiempo o se sale de la ruta, y el
  ranking del momento. Se apoya en el mapa en vivo del club que ya existe.

### C5. Cobros a alumnos

- Mensualidades dentro de la app (cuando exista la pasarela): quién pagó,
  recordatorio automático a quien no, historial.
- Mientras tanto: registro manual de pagos (Yape/Plin con comprobante, como
  en los eventos).

### C6. Mensajería coach–atleta

- Chat 1 a 1 y anuncios al grupo dentro de la app, para no depender de
  WhatsApp. Los comentarios por sesión ya existen; esto los amplía.

### C7. Plantillas compartibles y marketplace de planes

- El coach publica un plan plantilla (por ejemplo "Maratón de Lima en 16
  semanas") y lo **vende** a corredores sin coach. La plataforma cobra un
  porcentaje.
- El corredor que compra el plan puede luego contratar al coach: puente
  natural entre la app gratis y el coach de pago.

### C8. Asistente del coach con IA

- Propone ajustes de la semana para cada atleta (según cumplimiento, carga y
  comentarios) y el coach **aprueba o edita** antes de enviar. La IA nunca
  envía nada sola.
- Resumen del grupo para el lunes en 5 líneas.

---

## D. Otras ideas

| Idea | Descripción |
|---|---|
| **Puntaje híbrido** | Número de 0 a 100 que combina nivel de carrera (VDOT) y fuerza relativa al peso corporal. Niveles, evolución mensual y tarjeta para compartir. |
| **Rutas de Lima curadas** | Rutas recomendadas (Malecón, Costa Verde, Campo de Marte, Pentagonito…) con distancia, desnivel, iluminación, seguridad y mejor horario. Las crea la comunidad y los clubes. |
| **Seguridad para correr de noche** | Compartir ubicación con un contacto durante la carrera y aviso si no termina (se apoya en el SOS que ya existe). |
| **Health Connect / Apple Salud** | Importar carreras y FC de relojes sin pasar por Strava. |
| **Widget en pantalla de inicio** | Sesión de hoy, racha y km de la semana sin abrir la app. |
| **Modo sin internet** | Ver el plan de la semana y registrar el gym sin señal; se sincroniza después. |
| **Retos entre empresas y áreas** | Ligas por empresa para bienestar corporativo (ver plan de negocio). |
| **Retos solidarios** | Ampliar la "causa del club": km por una causa, con meta y aporte de marcas. |
| **Calendario de carreras del Perú** | Carreras próximas, inscribirse al plan con esa fecha objetivo en un toque. |
| **Compañeros de ritmo** | Encontrar gente que corre a tu ritmo y cerca de ti para entrenar juntos (con opción de privacidad). |
| **Accesibilidad** | Tamaños de letra grandes, contraste alto y lectura por voz de los datos clave. |
| **Inglés** | Traducción para llegar a otros países de la región o a extranjeros que viven en Perú. |

---

## Prioridades sugeridas

| Prioridad | Qué | Impacto | Esfuerzo | Por qué primero |
|---|---|---|---|---|
| 1 | A-1 Estudio de diseño + 4 plantillas | Alto | Medio | Es el diferencial visible y trae usuarios gratis |
| 2 | C1 Bandeja de atención del coach | Alto | Medio | Es lo que hace pagar al coach |
| 3 | B-1 "Tu día" con ajuste híbrido | Alto | Medio | Hace volver al corredor cada día |
| 4 | A-2 Tarjetas del gym | Medio | Bajo | Refuerza la identidad híbrida con poco esfuerzo |
| 5 | C2 Marca propia + link de invitación | Medio | Bajo | Justifica el plan Equipo y facilita traer alumnos |
| 6 | B-2 Plan híbrido anti-interferencia | Alto | Alto | Diferencial técnico real |
| 7 | A-3 Resumen mensual + medallas | Medio | Medio | Motivo para compartir cada mes |
| 8 | B-3 / B-4 Test de nivel y plan adaptativo | Medio | Medio | Calidad del entrenamiento gratis |
| 9 | C3 Calendario arrastrable | Medio | Alto | Comodidad del coach |
| 10 | A-4 Resumen anual | Alto (en diciembre) | Medio | Gran momento viral, hay que tenerlo listo para fin de año |

Las fases 5 (nutrición y peso) y 6 (web pública y cobro) de
[`PANEL.md`](PANEL.md) siguen en pie; estas ideas se intercalan según lo que
digan las entrevistas del plan de negocio.
