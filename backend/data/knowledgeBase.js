/**
 * Base de conocimiento del Coach (RAG).
 *
 * Cada entrada es un "documento" que el buscador (services/knowledgeBase.js)
 * indexa con BM25. Se usa de dos formas:
 *  - Con IA: los fragmentos más relevantes van al prompt de Gemini como
 *    fuente confiable (respuestas ancladas y con fuentes citadas).
 *  - Sin IA (sin API key, sin cuota, error o modo "sin IA" elegido por el
 *    usuario): el texto de la mejor entrada ES la respuesta.
 *
 * Por eso `answer` está escrito para leerse solo, en tono de coach, breve y
 * en markdown. `tags` y `questions` solo sirven para que la búsqueda acierte
 * (sinónimos y formas típicas de preguntar): agrega ahí cómo lo diría la gente.
 *
 * Categorías: running, entrenamiento, nutricion, salud, fuerza, pasos, app.
 * Mantener las respuestas de salud prudentes: orientan, no diagnostican.
 */
module.exports = [
  // ───────────────────────── Running ─────────────────────────
  {
    id: 'ritmo-que-es',
    category: 'running',
    title: '¿Qué es el ritmo (min/km)?',
    tags: ['ritmo', 'pace', 'minutos por kilometro', 'velocidad', 'rapido', 'lento'],
    questions: ['que es el ritmo', 'como se lee el ritmo', 'que significa 6:00 min/km', 'ritmo vs velocidad'],
    answer: `El **ritmo** es cuánto tardas en recorrer 1 km. Un ritmo de **6:00 min/km** significa 6 minutos por kilómetro.

- **Ritmo más bajo = más rápido** (5:00 es más rápido que 6:30).
- Para pasar a km/h: \`60 ÷ ritmo\`. Ej.: 6:00 → 10 km/h.
- En HybridPace el tracking muestra solo ritmo, que es lo que usan los corredores.

Tip: pregúntame *"¿a qué ritmo hago 10 km en 55 min?"* y te lo calculo.`,
  },
  {
    id: 'empezar-a-correr',
    category: 'running',
    title: 'Cómo empezar a correr desde cero',
    tags: ['principiante', 'empezar', 'comenzar', 'novato', 'desde cero', 'correr', 'trotar', 'caminar y correr'],
    questions: ['como empiezo a correr', 'nunca he corrido', 'plan para principiantes', 'no aguanto corriendo'],
    answer: `Empieza **alternando caminar y trotar**, 3 días por semana:

1. **Semana 1–2:** 1 min trotando + 2 min caminando × 8.
2. **Semana 3–4:** 2 min trotando + 1 min caminando × 8.
3. **Semana 5–6:** 5 min trotando + 1 min caminando × 4.
4. **Semana 7–8:** 20–30 min seguidos a ritmo cómodo.

Reglas de oro:
- Corre a un ritmo en el que **puedas hablar** (si no puedes, baja).
- Calienta 5 min caminando y termina estirando suave.
- Sube como máximo un **10 % por semana** el tiempo o los km.

Usa la pestaña **Tracking** para grabar cada salida y ver tu progreso en *Mis carreras*.`,
  },
  {
    id: 'plan-5k',
    category: 'running',
    title: 'Plan para tu primer 5K',
    tags: ['5k', '5 km', 'cinco kilometros', 'primera carrera', 'plan', 'carrera'],
    questions: ['como preparo un 5k', 'plan 5 kilometros', 'quiero correr 5k'],
    answer: `Si ya trotas 20 min seguidos, en **6 semanas** llegas al 5K:

| Semana | Día 1 | Día 2 | Día 3 (largo) |
|---|---|---|---|
| 1 | 20 min suave | 6×1 min rápido / 2 min suave | 3 km |
| 2 | 25 min suave | 6×1 min rápido | 3,5 km |
| 3 | 25 min suave | 4×3 min a ritmo 5K | 4 km |
| 4 | 30 min suave | 5×3 min a ritmo 5K | 4,5 km |
| 5 | 30 min suave | 3×5 min a ritmo 5K | 5 km suave |
| 6 | 20 min suave | 10 min + 4 rectas | **¡5K!** |

El 80 % de tus km deben ser **suaves** (puedes conversar).`,
  },
  {
    id: 'plan-10k',
    category: 'running',
    title: 'Cómo preparar un 10K',
    tags: ['10k', '10 km', 'diez kilometros', 'plan', 'carrera', 'mejorar marca'],
    questions: ['como preparo un 10k', 'plan 10 kilometros', 'quiero correr 10k'],
    answer: `Para un 10K entrena **8 semanas**, 3–4 días:

- **Rodaje suave** (2 días): 30–50 min conversando.
- **Calidad** (1 día): intervalos (5×1 km a ritmo 10K con 2 min de trote) o tempo (20 min a ritmo "cómodamente duro").
- **Tirada larga** (1 día): sube de 6 a 12 km, siempre lenta.
- Última semana: baja el volumen un 40 % y llega descansado.

Con una carrera reciente te puedo **predecir tu tiempo de 10K**: pregúntame *"¿cuánto haría en 10K?"*.`,
  },
  {
    id: 'media-maraton',
    category: 'running',
    title: 'Media maratón y maratón',
    tags: ['media maraton', '21k', '21 km', 'maraton', '42k', '42 km', 'larga distancia', 'tirada larga', 'taper'],
    questions: ['como preparo una media maraton', 'plan maraton', 'que es el taper'],
    answer: `- **Media maratón (21K):** 10–12 semanas, con tirada larga que llegue a 16–18 km.
- **Maratón (42K):** 16–18 semanas, tirada larga hasta 30–32 km y ya con base de 30+ km/semana.

Claves:
- La **tirada larga** es lenta (1:00–1:30 min/km más lento que tu ritmo de carrera).
- Practica la **hidratación y los geles** en los entrenamientos, nunca algo nuevo el día de la carrera.
- **Taper:** las últimas 2–3 semanas bajas volumen (−20 %, −40 %, −60 %) manteniendo algo de ritmo.
- Si nunca corriste más de 10K, primero haz una media.`,
  },
  {
    id: 'tipos-entrenamiento',
    category: 'running',
    title: 'Intervalos, fartlek, tempo y rodaje',
    tags: ['intervalos', 'series', 'fartlek', 'tempo', 'umbral', 'rodaje', 'cuestas', 'velocidad', 'mejorar ritmo'],
    questions: ['como mejoro mi ritmo', 'que son los intervalos', 'que es fartlek', 'como ser mas rapido'],
    answer: `Para correr **más rápido** combina:

- **Rodaje suave:** la base (70–80 % de la semana).
- **Intervalos:** tramos rápidos con descanso. Ej.: 6×400 m rápido / 200 m trote.
- **Tempo / umbral:** 15–25 min a ritmo "cómodamente duro" (frases cortas).
- **Fartlek:** "juego de velocidad": cambia de ritmo libremente (poste a poste).
- **Cuestas:** 6–8 subidas de 30–60 s; fuerza y técnica.

Haz **1–2 sesiones de calidad por semana**, nunca días seguidos.`,
  },
  {
    id: 'zonas-fc',
    category: 'running',
    title: 'Zonas de frecuencia cardiaca',
    tags: ['frecuencia cardiaca', 'pulso', 'fc maxima', 'zonas', 'pulsaciones', 'reloj', 'z2', 'zona 2'],
    questions: ['cuales son mis zonas de frecuencia cardiaca', 'que es la zona 2', 'como calculo mi fc maxima'],
    answer: `Estimación rápida de **FC máxima**: \`208 − 0,7 × edad\` (más fiable que 220 − edad; lo ideal es medirla).

| Zona | % FC máx | Sensación | Para qué |
|---|---|---|---|
| Z1 | 50–60 % | muy fácil | recuperación |
| Z2 | 60–70 % | conversas | base aeróbica, quema grasa |
| Z3 | 70–80 % | frases cortas | tempo |
| Z4 | 80–90 % | pocas palabras | umbral, intervalos |
| Z5 | 90–100 % | sin aliento | sprints |

En **Explorar → Entrenamiento** puedes guardar tu FC máx y en reposo para un análisis más fino.`,
  },
  {
    id: 'cadencia-tecnica',
    category: 'running',
    title: 'Técnica de carrera y cadencia',
    tags: ['tecnica', 'cadencia', 'zancada', 'pisada', 'postura', 'pasos por minuto', 'talon'],
    questions: ['como debo pisar', 'cual es la cadencia ideal', 'mejorar tecnica de carrera'],
    answer: `- **Cadencia:** muchos corredores rinden bien entre **165–180 pasos/min**. Si estás muy por debajo, súbela un 5 % (pasos más cortos y rápidos).
- **Pisada:** que el pie caiga **debajo de la cadera**, no muy adelante. No fuerces cambiar talón → antepié de golpe.
- **Postura:** mirada al frente, hombros relajados, ligera inclinación desde los tobillos.
- **Brazos:** a 90°, hacia adelante y atrás (no cruzando el pecho).`,
  },
  {
    id: 'respiracion-flato',
    category: 'running',
    title: 'Respiración y flato (dolor de costado)',
    tags: ['respiracion', 'respirar', 'flato', 'dolor de costado', 'ahogo', 'me ahogo', 'falta de aire'],
    questions: ['como respirar al correr', 'me da flato', 'me duele el costado al correr', 'me ahogo corriendo'],
    answer: `**Respiración:** usa nariz y boca a la vez, respira con el abdomen. Un patrón útil en ritmo suave es 3 pasos inhalando / 2 exhalando.

**Flato:**
1. Baja el ritmo y respira profundo.
2. Presiona con los dedos la zona que duele y exhala fuerte.
3. Evita comer pesado 2 h antes y beber mucho de golpe.

Si te ahogas siempre, vas **demasiado rápido**: baja hasta poder hablar.`,
  },
  {
    id: 'calentamiento',
    category: 'running',
    title: 'Calentamiento y enfriamiento',
    tags: ['calentar', 'calentamiento', 'enfriamiento', 'estirar', 'estiramientos', 'movilidad', 'antes de correr'],
    questions: ['como caliento antes de correr', 'debo estirar antes o despues', 'que hago despues de correr'],
    answer: `**Antes (8–10 min):** 5 min caminando o trote muy suave + movilidad dinámica: rodillas arriba, talones al glúteo, balanceo de piernas, zancadas.

**Después (5–10 min):** camina hasta bajar pulsaciones y haz estiramientos **suaves y estáticos** (gemelos, cuádriceps, isquios, glúteo) 20–30 s cada uno.

Los estiramientos estáticos largos mejor **después**, no antes de correr rápido. En **Gimnasio** hay ejercicios de la categoría *calentamiento* y *flexibilidad* para armar tu rutina.`,
  },
  {
    id: 'zapatillas',
    category: 'running',
    title: 'Elegir zapatillas para correr',
    tags: ['zapatillas', 'zapatos', 'calzado', 'tenis', 'pronador', 'supinador', 'amortiguacion'],
    questions: ['que zapatillas compro', 'cada cuanto cambio las zapatillas', 'soy pronador'],
    answer: `- Elige por **comodidad**: pruébalas por la tarde, con tus medias de correr, y que sobre ~1 dedo en la punta.
- Para empezar, una zapatilla **neutra con buena amortiguación** sirve a la mayoría.
- Cámbialas cada **600–800 km** o si notas la suela muy gastada o molestias nuevas.
- Si tienes dolores recurrentes, un estudio de pisada con un especialista puede ayudar.`,
  },
  {
    id: 'correr-calor-altura',
    category: 'running',
    title: 'Correr con calor, humedad o en altura',
    tags: ['calor', 'sol', 'verano', 'humedad', 'altura', 'cusco', 'arequipa', 'puno', 'sierra', 'soroche', 'lima'],
    questions: ['como corro con calor', 'correr en la altura', 'voy a correr en cusco'],
    answer: `**Calor/humedad (ej. verano en Lima):**
- Corre temprano o al atardecer, gorra y bloqueador.
- Baja el ritmo 15–30 s/km: es normal.
- Bebe antes y durante; con > 1 h agrega electrolitos.

**Altura (Cusco, Puno, Arequipa):**
- Los primeros 2–3 días solo suave o caminata: el cuerpo se adapta.
- Espera ritmos más lentos y pulso más alto.
- Hidrátate bien; si hay mareo fuerte, dolor de cabeza intenso o náusea, para y baja intensidad.`,
  },
  // ───────────────────────── Entrenamiento ─────────────────────────
  {
    id: 'descanso-recuperacion',
    category: 'entrenamiento',
    title: 'Descanso y recuperación',
    tags: ['descanso', 'recuperacion', 'sueño', 'dormir', 'cansancio', 'fatiga', 'sobreentrenamiento', 'dias de descanso'],
    questions: ['cuantos dias debo descansar', 'estoy muy cansado', 'como me recupero mejor', 'puedo correr todos los dias'],
    answer: `La mejora ocurre **mientras descansas**:

- Duerme **7–9 h**.
- Deja al menos **1–2 días** suaves o de descanso por semana.
- No pongas dos sesiones duras seguidas.
- Señales de exceso: pulso en reposo más alto de lo normal, mal sueño, piernas pesadas varios días, desgano. Si aparecen, toma 2–3 días suaves.

En **Explorar → Entrenamiento** el análisis de carga (ACWR/TSB) te avisa si estás subiendo demasiado rápido.`,
  },
  {
    id: 'agujetas',
    category: 'entrenamiento',
    title: 'Agujetas (dolor muscular tardío)',
    tags: ['agujetas', 'dolor muscular', 'doms', 'me duelen las piernas', 'adolorido'],
    questions: ['me duelen las piernas despues de entrenar', 'que hago con las agujetas', 'puedo entrenar con agujetas'],
    answer: `Las **agujetas** aparecen 24–72 h después de un esfuerzo nuevo o intenso. Son normales.

- Muévete suave (caminar, bici suave, movilidad): ayuda más que el reposo total.
- Duerme bien y come proteína.
- Puedes entrenar **suave**; evita otra sesión intensa del mismo músculo.

Si el dolor es **punzante, localizado en un punto** o no mejora en una semana, no es agujeta: consulta a un profesional.`,
  },
  {
    id: 'regla-10',
    category: 'entrenamiento',
    title: 'Cuánto aumentar por semana (regla del 10 %)',
    tags: ['aumentar', 'progresar', 'subir kilometros', 'volumen', 'regla del 10', 'cuanto correr'],
    questions: ['cuantos km debo correr por semana', 'cuanto puedo aumentar', 'como progreso sin lesionarme'],
    answer: `Sube el volumen semanal **como máximo ~10 %** y cada 3–4 semanas haz una **semana de descarga** (−20/30 %).

Ejemplo: 15 → 16,5 → 18 → 13 (descarga) → 19 km.

Las lesiones suelen venir de **subir demasiado rápido**, no de correr mucho.`,
  },
  // ───────────────────────── Salud ─────────────────────────
  {
    id: 'lesiones-comunes',
    category: 'salud',
    title: 'Molestias comunes del corredor',
    tags: ['lesion', 'dolor', 'rodilla', 'periostitis', 'tibia', 'canilla', 'fascitis', 'planta del pie', 'cintilla', 'tendon de aquiles', 'talon'],
    questions: ['me duele la rodilla al correr', 'me duele la canilla', 'dolor en la planta del pie', 'me duele el talon'],
    answer: `Orientación general (no reemplaza a un profesional):

- **Rodilla (delante/alrededor de la rótula):** suele ser exceso de carga; baja volumen y fortalece glúteo y cuádriceps.
- **Canilla (periostitis):** típica al empezar o subir rápido; reduce km y superficie dura.
- **Planta/talón (fascitis):** peor al levantarte; estira gemelos y planta, masajea con una pelota.
- **Tendón de Aquiles:** baja intensidad y cuestas; ejercicios excéntricos de gemelo.

🚩 **Para y consulta** si hay hinchazón, dolor que te hace cojear, dolor en reposo o que empeora al correr.`,
  },
  {
    id: 'calambres',
    category: 'salud',
    title: 'Calambres',
    tags: ['calambre', 'calambres', 'contractura', 'se me sube el gemelo', 'tiron'],
    questions: ['que hago con un calambre', 'por que me dan calambres'],
    answer: `Durante el calambre: **para, estira suave** el músculo (gemelo: punta del pie hacia ti) y masajea.

Para prevenir:
- Aumenta la distancia poco a poco (la fatiga es la causa principal).
- Hidrátate y agrega **sodio/electrolitos** en salidas largas o con calor.
- Fortalece gemelos e isquios.`,
  },
  {
    id: 'senales-alarma',
    category: 'salud',
    title: 'Señales de alarma: cuándo parar',
    tags: ['dolor de pecho', 'mareo', 'desmayo', 'palpitaciones', 'emergencia', 'parar', 'alarma', 'falta de aire'],
    questions: ['me duele el pecho al correr', 'me maree corriendo', 'cuando debo parar'],
    answer: `🚨 **Detente y busca ayuda médica** si sientes:
- Dolor u opresión en el **pecho**, brazo o mandíbula.
- **Mareo fuerte**, visión borrosa o sensación de desmayo.
- Palpitaciones irregulares o falta de aire desproporcionada.
- Confusión o dejas de sudar con mucho calor (golpe de calor).

En Perú, emergencias: **SAMU 106** · Bomberos **116**.

Consejo: cuando corras sola/o, comparte tu **carrera en vivo** (Tracking) para que alguien vea tu ubicación.`,
  },
  // ───────────────────────── Nutrición ─────────────────────────
  {
    id: 'hidratacion',
    category: 'nutricion',
    title: 'Hidratación',
    tags: ['agua', 'hidratacion', 'hidratarme', 'beber', 'tomar agua', 'electrolitos', 'sales', 'isotonica', 'sed'],
    questions: ['cuanta agua debo tomar', 'como me hidrato', 'necesito bebida isotonica'],
    answer: `- **Día a día:** una guía práctica es ~**35 ml por kg** de peso (60 kg ≈ 2,1 L), más si hace calor.
- **Antes de correr:** 300–500 ml 1–2 h antes.
- **Durante:** en salidas de **> 45–60 min**, 400–800 ml por hora a sorbos.
- **Electrolitos:** con > 1 h, calor o sudor salado (manchas blancas en la ropa).
- **Después:** orina clara = bien hidratada/o.

Pregúntame *"¿cuánta agua tomo si peso 70 kg?"* y lo calculo.`,
  },
  {
    id: 'comer-antes',
    category: 'nutricion',
    title: 'Qué comer antes de correr o entrenar',
    tags: ['comer antes', 'desayuno', 'antes de correr', 'pre entreno', 'ayunas', 'energia', 'carbohidratos'],
    questions: ['que como antes de correr', 'puedo correr en ayunas', 'que desayuno antes de entrenar'],
    answer: `- **2–3 h antes:** comida normal con carbohidratos y poca grasa/fibra (avena con plátano, pan con palta y huevo, arroz con pollo).
- **30–60 min antes:** algo ligero: un plátano, pan con mermelada, una galleta de avena.
- **En ayunas:** posible en rodajes suaves de < 1 h si te sientes bien; para series o tiradas largas, mejor comer.
- Nunca pruebes comida nueva el día de una carrera.`,
  },
  {
    id: 'comer-despues',
    category: 'nutricion',
    title: 'Qué comer después de entrenar',
    tags: ['comer despues', 'post entreno', 'recuperar', 'proteina', 'batido', 'despues de correr'],
    questions: ['que como despues de correr', 'necesito proteina despues de entrenar'],
    answer: `En las **2 h siguientes** combina **carbohidratos + proteína**:
- Yogur con fruta y avena.
- Pan con huevo o queso + fruta.
- Arroz/papa/quinua con pollo, pescado o menestras.
- Un vaso de leche con plátano.

Proteína diaria orientativa: **1,2–2 g por kg** de peso si entrenas seguido.`,
  },
  {
    id: 'bajar-peso',
    category: 'nutricion',
    title: 'Bajar de peso corriendo y caminando',
    tags: ['bajar de peso', 'adelgazar', 'quemar grasa', 'perder peso', 'calorias', 'deficit', 'barriga'],
    questions: ['como bajo de peso', 'cuantas calorias quemo corriendo', 'correr sirve para adelgazar'],
    answer: `- Se baja de peso con un **déficit calórico moderado** (comer algo menos de lo que gastas), no con dietas extremas.
- Correr quema aprox. **1 kcal por kg y por km** (70 kg × 5 km ≈ 350 kcal). Caminar, ~la mitad por km.
- **Suma pasos:** 8.000–10.000 pasos diarios marcan diferencia.
- Agrega **2 días de fuerza** para mantener músculo.
- Prioriza proteína, verduras y duerme bien.

Pregúntame *"¿cuántas calorías quemo en 5 km?"* y lo calculo con tu peso.`,
  },
  // ───────────────────────── Fuerza / gimnasio ─────────────────────────
  {
    id: 'fuerza-corredores',
    category: 'fuerza',
    title: 'Fuerza para corredores',
    tags: ['fuerza', 'gimnasio', 'pesas', 'piernas', 'gluteo', 'core', 'sentadilla', 'corredores', 'prevenir lesiones'],
    questions: ['que ejercicios de fuerza hago para correr', 'pesas para corredores', 'rutina de piernas para correr'],
    answer: `2 sesiones por semana de **30–40 min** reducen lesiones y mejoran tu economía de carrera:

- **Sentadilla** o prensa: 3×8–12
- **Peso muerto rumano:** 3×8–10
- **Zancadas / step-up:** 3×10 por pierna
- **Elevación de talones (gemelos):** 3×15
- **Puente de glúteo:** 3×12
- **Plancha y plancha lateral:** 3×30–45 s

En **Gimnasio** puedes armar esta rutina con la librería de ejercicios y la app te sugiere el peso de cada sesión.`,
  },
  {
    id: 'progresion-carga',
    category: 'fuerza',
    title: 'Progresión de carga (doble progresión)',
    tags: ['progresion', 'subir peso', 'cuanto peso', 'estancado', 'doble progresion', 'series', 'repeticiones', 'reps'],
    questions: ['cuando subo de peso', 'me estanque en el gimnasio', 'como funciona la progresion de carga'],
    answer: `La app usa **doble progresión**:
1. Eliges un rango de reps (ej. 8–12).
2. Cuando completas **todas las series en el tope** del rango (12), la próxima sesión **sube el peso** (incremento del ejercicio) y vuelves a 8.
3. Si un salto es muy grande (> 20 %), hace un **puente** de reps intermedio.
4. Si te **estancas** varias sesiones, baja ~10 % y vuelve a subir.

Lo ves en el workout como **"Objetivo de hoy"** y **"Próxima sesión"**.`,
  },
  {
    id: 'hipertrofia',
    category: 'fuerza',
    title: 'Ganar músculo (hipertrofia)',
    tags: ['ganar musculo', 'hipertrofia', 'volumen', 'masa muscular', 'crecer', 'series por semana'],
    questions: ['como gano musculo', 'cuantas series por musculo', 'cuanto descanso entre series'],
    answer: `- **Volumen:** 10–20 series efectivas por grupo muscular por semana.
- **Reps:** 6–15 cerca del fallo (quedan 1–3 reps en reserva).
- **Descanso:** 1,5–3 min en básicos, 1–2 min en accesorios.
- **Frecuencia:** cada músculo 2 veces por semana.
- **Proteína:** 1,6–2,2 g/kg y ligero superávit calórico.
- Progresa la carga poco a poco (la app lo hace por ti).`,
  },
  // ───────────────────────── Pasos / salud general ─────────────────────────
  {
    id: 'pasos-diarios',
    category: 'pasos',
    title: '¿Cuántos pasos al día?',
    tags: ['pasos', '10000 pasos', 'caminar', 'caminata', 'sedentario', 'pasos diarios', 'cuantos pasos'],
    questions: ['cuantos pasos debo dar al dia', 'sirve caminar 10000 pasos', 'cuantos pasos son un km'],
    answer: `- Los beneficios de salud aumentan claramente hasta **7.000–10.000 pasos/día**.
- **1 km ≈ 1.300 pasos** caminando (depende de tu altura) y ~100 pasos por minuto a paso normal.
- Truco: suma caminatas cortas de 10 min después de cada comida.

En HybridPace tus pasos son **moneda** del monedero y cuentan en tus **retos**: pregúntame *"¿cuántos pasos llevo hoy?"*.`,
  },
  {
    id: 'imc',
    category: 'salud',
    title: 'IMC (índice de masa corporal)',
    tags: ['imc', 'indice de masa corporal', 'peso ideal', 'sobrepeso', 'obesidad'],
    questions: ['cual es mi imc', 'como calculo el imc', 'cual es mi peso ideal'],
    answer: `**IMC = peso (kg) ÷ altura² (m)**.

| IMC | Clasificación OMS |
|---|---|
| < 18,5 | bajo peso |
| 18,5–24,9 | normal |
| 25–29,9 | sobrepeso |
| ≥ 30 | obesidad |

Es una referencia general: no distingue músculo de grasa. Pregúntame *"mi IMC si peso 68 kg y mido 1,65"* o registra peso y altura en tu **Perfil** y lo calculo solo.`,
  },
  // ───────────────────────── Uso de la app ─────────────────────────
  {
    id: 'app-carrera-en-vivo',
    category: 'app',
    title: 'Cómo compartir una carrera en vivo',
    tags: ['carrera en vivo', 'tracking', 'compartir ubicacion', 'gps', 'link', 'codigo de sala', 'transmitir', 'espectadores'],
    questions: ['como comparto mi carrera en vivo', 'como funciona el tracking', 'como me siguen mis amigos'],
    answer: `1. Ve a la pestaña **Tracking** y toca **Iniciar carrera**.
2. Opcional: carga una ruta **.gpx** para que te guíe y avise si te sales.
3. Comparte el **código de 6 letras** o el **link**: tus amigos te ven en el mapa desde la app o el navegador (sin cuenta).
4. Para entrar, cada espectador escribe **su nombre**: así sabes quién te manda ánimos.
5. Al terminar verás el resumen y podrás crear la **vista 3D** para tus historias.

Consejo: activa "sin restricción de batería" cuando la app lo pida para que el GPS no se pause.`,
  },
  {
    id: 'app-espectador',
    category: 'app',
    title: 'Cómo ver a un corredor y mandarle ánimos',
    tags: ['espectador', 'ver corredor', 'unirse a sala', 'animos', 'power ups', 'turbo', 'aplausos', 'chat en vivo'],
    questions: ['como veo a mi amigo correr', 'como me uno a una sala', 'como mando animos', 'que son los power ups'],
    answer: `1. En **Tracking → Unirse como espectador**, escribe el código de 6 letras y **tu nombre**.
2. Verás el mapa en vivo, la distancia, el ritmo y cuánto le falta (si tiene ruta).
3. Manda **power-ups** (🔥 turbo, 💧 agua, 👏 aplausos, 🏁 último km, ⚡ ritmo, 💪 fuerza) o un **🎙️ ánimo de voz**: el corredor lo **escucha** en voz alta con tu nombre.
4. Si la carrera ya terminó, igual puedes abrirla para ver el **recorrido completo, el resumen y el 3D**.`,
  },
  {
    id: 'app-3d',
    category: 'app',
    title: 'Recorrido en 3D y compartir en historias',
    tags: ['3d', 'tres d', 'relieve', 'desnivel', 'subidas', 'montaña', 'historia', 'historias', 'instagram', 'compartir', 'guardar imagen', 'sticker'],
    questions: ['como veo mi carrera en 3d', 'como comparto en historias', 'como guardo la imagen de mi recorrido'],
    answer: `Abre una carrera en **Tracking → Mis carreras** (o el resumen al terminar) y toca **Ver en 3D**:

- Arrastra para **girar**, pellizca para **acercar** y usa ▶ para el **vuelo animado** sobre tu ruta.
- El terreno es real (elevación + imagen satelital) y la ruta se colorea por **pendiente**: verde llano, amarillo/rojo subidas.
- Ajusta la **exageración del relieve** para que los desniveles se noten.
- **Historia 9:16**: imagen lista para Instagram/WhatsApp con km, tiempo, ritmo y desnivel.
- **Sticker**: fondo transparente para pegar sobre tu propia foto.
- **Guardar** la deja en tu galería (álbum *HybridPace*).`,
  },
  {
    id: 'app-eliminar-carrera',
    category: 'app',
    title: 'Eliminar o recuperar una carrera',
    tags: ['eliminar', 'borrar', 'papelera', 'recuperar', 'restaurar', 'carrera', 'mis carreras'],
    questions: ['como elimino una carrera', 'borre una carrera sin querer', 'donde esta la papelera'],
    answer: `- **Eliminar:** en *Mis carreras* desliza la carrera hacia la izquierda, o ábrela y toca 🗑️.
- Va a la **papelera** 15 días: desde ahí puedes **restaurarla** o borrarla para siempre.
- Una carrera eliminada deja de verse para los espectadores.
- No se puede eliminar una carrera que sigue en curso: termínala primero.`,
  },
  {
    id: 'app-retos',
    category: 'app',
    title: 'Retos de pasos con amigos',
    tags: ['reto', 'retos', 'desafio', 'competir', 'amigos', 'apuesta', 'codigo de invitacion'],
    questions: ['como creo un reto', 'como me uno a un reto', 'como funcionan las apuestas'],
    answer: `- **Crear:** pestaña **Pasos → Crear reto**; comparte el código de 6 caracteres.
- **Unirse:** **Pasos → Unirse** e ingresa el código.
- Registra tus pasos cada día; gana quien sume más al final.
- **Con apuesta:** ambos apuestan N pasos de su monedero y el ganador se lleva 2N (empate = reembolso).`,
  },
  {
    id: 'app-xp-niveles',
    category: 'app',
    title: 'XP, niveles y recompensas',
    tags: ['xp', 'nivel', 'niveles', 'experiencia', 'recompensas', 'titulo', 'avatar', 'subir de nivel'],
    questions: ['como subo de nivel', 'como gano xp', 'que recompensas hay'],
    answer: `- Ganas **1 XP por cada 10 pasos** registrados.
- Nivel 1 cuesta 1.000 XP y cada nivel pide un poco más: \`XP total = 1000 × L × (L+1) / 2\`.
- Cada 10 niveles desbloqueas **título + avatar** (Caminante, Maratonista, Ultramaratonista, Leyenda, Titán).
- Pregúntame *"¿cuánto me falta para subir de nivel?"*.`,
  },
  {
    id: 'app-monedero',
    category: 'app',
    title: 'Monedero de pasos y tienda',
    tags: ['monedero', 'saldo', 'tienda', 'comprar', 'skins', 'portadas', 'stickers', 'moneda'],
    questions: ['para que sirven mis pasos', 'como compro en la tienda', 'cuanto saldo tengo'],
    answer: `Tus pasos registrados son **moneda**: el saldo sube con tus pasos (máximo por día entre retos) y lo gastas en la **tienda**: skins y estelas del Sprint, portadas premium y packs de stickers. También sirve para **apostar** en retos. Lo ves en **Explorar → Monedero**.`,
  },
  {
    id: 'app-gpx',
    category: 'app',
    title: 'Rutas GPX y mapas sin conexión',
    tags: ['gpx', 'ruta', 'rutas', 'mapa sin conexion', 'offline', 'fuera de ruta', 'navegacion'],
    questions: ['como cargo una ruta gpx', 'puedo usar el mapa sin datos', 'me avisa si me salgo de la ruta'],
    answer: `- Al iniciar una carrera elige **Cargar ruta .gpx** (de Strava, Wikiloc, Komoot…).
- Si te alejas **> 50 m** te avisa por voz y vibración; al volver, "Volviste a la ruta".
- En **Explorar → Rutas**, abre el GPX y toca **Guardar mapa para usar sin datos** antes de salir.`,
  },
  {
    id: 'app-bateria-gps',
    category: 'app',
    title: 'El GPS se pausa o no cuenta km',
    tags: ['gps', 'bateria', 'no cuenta', 'se pausa', 'sin señal', 'precision', 'modo bolsillo', 'pantalla apagada'],
    questions: ['el gps no cuenta los km', 'se pausa el tracking', 'sin señal gps', 'gastar menos bateria'],
    answer: `- Acepta **quitar la optimización de batería** cuando la app lo pida (Xiaomi, Samsung y Huawei pausan el GPS si no).
- Mira el indicador **GPS ±N m**: verde ≤ 15 m es ideal; > 30 m no suma km para no inflar la distancia.
- Sal unos segundos a cielo abierto antes de iniciar.
- Usa el **modo bolsillo** (pantalla negra) para ahorrar batería.
- Si te quedas sin datos, los puntos se guardan y se suben al volver la señal.`,
  },
  {
    id: 'app-sprint-ligas',
    category: 'app',
    title: 'Juego Sprint y ligas semanales',
    tags: ['sprint', 'juego', 'ligas', 'liga', 'ranking', 'leaderboard', 'intentos', 'divisiones'],
    questions: ['como juego sprint', 'como funcionan las ligas', 'como consigo intentos'],
    answer: `- **Sprint:** juego dentro de **Explorar**. Cada **2.000 pasos** de hoy = 1 intento; con ≥ 8.000 pasos tienes **escudo**.
- **Ligas:** cada semana compites en un grupo por puntos; los mejores **ascienden** de división y los últimos descienden. Se cierran el domingo (hora de Lima).`,
  },
  {
    id: 'app-sos',
    category: 'app',
    title: 'Botón SOS y contactos de emergencia',
    tags: ['sos', 'emergencia', 'seguridad', 'whatsapp', 'caida', 'accidente', 'contactos', 'ayuda', 'inactividad'],
    questions: ['como funciona el sos', 'como aviso si me pasa algo', 'como agrego contactos de emergencia', 'detecta caidas'],
    answer: `🆘 **SOS mientras corres:**
- Agrega hasta **3 contactos** en **Explorar → Seguridad SOS**.
- En la carrera, el botón **SOS** abre WhatsApp con tu **ubicación (Google Maps)** y el **enlace en vivo** para que te sigan.
- Si activas la **detección automática**, la app te pregunta *"¿Estás bien?"* cuando detecta una **caída** (acelerómetro) o que llevas **X minutos sin moverte**. Si no respondes en 30 s, avisa sola a tus contactos y a tus espectadores.`,
  },
  {
    id: 'app-records-segmentos',
    category: 'app',
    title: 'Récords personales y segmentos',
    tags: ['record', 'records', 'pr', 'marca personal', 'medalla', 'segmento', 'segmentos', 'rey de la montaña', 'kom', 'ranking'],
    questions: ['como se calculan mis records', 'que es un segmento', 'como creo un segmento', 'como gano una medalla'],
    answer: `🏅 **Récords:** al terminar cada carrera busco tu **mejor 1K, 5K, 10K, 21K y 42K** dentro de ella (aunque hayas corrido más). Si mejoras, hay confeti, te lo digo por voz y puedes **compartir la medalla**.

👑 **Segmentos:** tramos fijos (una subida, una vuelta al parque). Créalos desde una carrera en **Mis carreras → Crear segmento**. Se detectan solos cada vez que pasas por ahí y tienen **ranking**: el más rápido es el *rey de la montaña*.`,
  },
  {
    id: 'app-coach-maraton',
    category: 'app',
    title: 'Coach de maratón: perfil, check-in del domingo y bitácora del running',
    tags: ['coach', 'check-in', 'veredicto', 'lesion', 'dolor', 'rodilla', 'tobillo', 'fc suave', 'semana tipo', 'hoja', 'importar plan', 'bitacora'],
    questions: ['como funciona el check-in', 'como registro mis lesiones', 'como importo mi plan', 'como decide el coach', 'que pasa si me duele'],
    answer: `🏃 En **Explorar → Coach de maratón**:

- **Mi perfil**: marcas, lesiones (zona, lado, diagnóstico, qué las empeora), FC máx y tu **rango suave en ppm** (si tu suave es 140–155, la app no lo trata como "zona 3"), sueño, objetivo, ritmos, **semana tipo** (qué día es calidad, fondo, gym), días especiales, aprendizajes y nutrición.
- **Check-in del domingo**: la app junta sola tu Entrenamiento (ACWR, CTL/ATL/TSB, VDOT), tus sesiones, el riesgo de Mi progreso, km vs plan y zapatillas. Tú pones el **dolor 0–10** de cada lesión, sueño, si estás enfermo y las carreras de la semana siguiente.
- **Veredicto**: seguir / mantener / bajar (o parar / no entrenar), **solo lo que cambia día por día** y **una cosa a vigilar**.
- **Reglas**: ACWR 0,8–1,3 y TSB ≥ −20 → sigues; ACWR 1,3–1,5 o TSB < −20 → mantienes; ACWR > 1,5, TSB < −30 o riesgo alto → bajas ~25 %; dolor ≥ 4, que cambia la pisada o > 3 días → paras y fisio; fiebre o síntomas bajo el cuello → no entrenas. Zapatilla a 800 km → cambio antes del fondo.
- **Tu propia hoja**: en Plan de carrera → "Importar mi hoja" pegas tus filas (fecha, sesión, km) y ese plan manda.
- La **bitácora del running** guarda cada semana: veredicto, km, dolor y sueño.`,
  },
  {
    id: 'app-plan',
    category: 'app',
    title: 'Plan de entrenamiento con calendario',
    tags: ['plan', 'calendario', 'carrera objetivo', 'maraton', 'media maraton', '10k', '5k', 'hoy toca', 'semanas'],
    questions: ['como hago un plan', 'como preparo mi carrera', 'que me toca hoy', 'como se marcan las sesiones'],
    answer: `📅 En **Explorar → Plan de carrera** eliges **5K, 10K, 21K o 42K**, la **fecha** y cuántos **días por semana** puedes correr. Armo el plan semana a semana (base → construcción → afinamiento) con rodajes, series, tempo y fondo.

- Al abrir la app verás **"Hoy toca"**.
- Si corres ese día con el tracking, la sesión se **marca sola** ✅.
- Pregúntame *"¿qué me toca hoy?"* cuando quieras.`,
  },
  {
    id: 'app-clubes',
    category: 'app',
    title: 'Clubes, feed y retos solidarios',
    tags: ['club', 'clubes', 'grupo', 'equipo', 'amigos', 'feed', 'reacciones', 'solidario', 'causa', 'donacion', 'salida grupal'],
    questions: ['como creo un club', 'como me uno a un club', 'que es el reto solidario', 'donde veo las carreras de mis amigos'],
    answer: `👥 **Clubes** (Explorar → Clubes): crea uno y comparte el **código**. Tienen **ranking del mes**, **meta colectiva** de km, **salidas grupales** y ves quién está **corriendo en vivo**.

💚 **Reto solidario:** el club elige una **causa** y una meta de km; los km de todos suman (ej. *"1 km = 1 sol para el albergue"*).

📰 **Feed:** las carreras de tus compañeros de club y rivales de retos. Reacciona con 🔥👏💪 (si está en vivo, ¡lo escucha!).`,
  },
  {
    id: 'app-zapatillas',
    category: 'app',
    title: 'Kilometraje de zapatillas',
    tags: ['zapatillas', 'tenis', 'calzado', 'zapatos', 'kilometraje', 'cambiar zapatillas', 'desgaste'],
    questions: ['cuando cambio mis zapatillas', 'cuantos km duran las zapatillas', 'como registro mis zapatillas'],
    answer: `👟 Las zapatillas de running duran **600–800 km** (menos si pesas más o corres en asfalto). Después la espuma pierde amortiguación y sube el riesgo de lesión.

En **Explorar → Zapatillas** registra las tuyas: cada carrera suma km a la **activa**. Te aviso a los **600 km** y te recomiendo cambiarlas a los **800 km**.`,
  },
  {
    id: 'app-clima',
    category: 'app',
    title: 'Clima, UV y calidad del aire antes de salir',
    tags: ['clima', 'tiempo', 'lluvia', 'calor', 'uv', 'sol', 'aire', 'contaminacion', 'mejor hora', 'cuando salir'],
    questions: ['a que hora salgo a correr', 'hace mucho calor para correr', 'como esta el aire hoy', 'indice uv'],
    answer: `🌤️ En la pestaña **Tracking** verás el **clima de las próximas horas** (temperatura, lluvia, **índice UV** y **calidad del aire**) y la **mejor hora para salir**.

- UV ≥ 8: evita 11:00–15:00, usa gorra y bloqueador.
- Calidad del aire mala: mejor temprano o en interior.
- Más de 28 °C: baja el ritmo y lleva agua.`,
  },
  {
    id: 'app-pasos-auto',
    category: 'app',
    title: 'Conteo automático de pasos',
    tags: ['pasos automaticos', 'podometro', 'sensor', 'contar pasos', 'registrar pasos', 'automatico'],
    questions: ['la app cuenta mis pasos sola', 'como activo el podometro', 'por que no cuenta mis pasos'],
    answer: `👟 En **Pasos** activa **"Contar pasos automáticamente"**: la app usa el **podómetro del celular** (permiso de *actividad física*) y suma los pasos del día. Con un toque los **registras en tus retos**.

Si no cuenta: revisa el permiso de actividad física y que el ahorro de batería no cierre la app.`,
  },
  {
    id: 'app-coach-voz',
    category: 'app',
    title: 'Coach de voz durante la carrera',
    tags: ['voz', 'como voy', 'coach de voz', 'microfono', 'hablar', 'manos libres', 'audio'],
    questions: ['como pregunto como voy', 'puedo hablarle a la app mientras corro', 'coach de voz'],
    answer: `🎙️ Mientras corres toca el botón de **micrófono** y pregunta: *"¿cómo voy?"*, *"¿qué ritmo llevo?"*, *"¿cuánto llevo?"*, *"¿cuánto tiempo?"* o *"¿cuánto falta?"* (si cargaste una ruta). Te respondo en voz alta.

Si el micrófono no está disponible, al tocarlo te leo el resumen completo.`,
  },
  {
    id: 'app-progreso',
    category: 'app',
    title: 'Dashboard de progreso y riesgo de lesión',
    tags: ['progreso', 'dashboard', 'estadisticas', 'km por semana', 'tendencia', 'acwr', 'lesion', 'carga', 'hora favorita'],
    questions: ['donde veo mi progreso', 'que es el acwr', 'como se calcula el riesgo de lesion', 'estoy mejorando'],
    answer: `📈 En **Explorar → Mi progreso** ves **km por semana**, la **tendencia de tu ritmo**, tu **ACWR** (carga de 7 días ÷ media de 28 días), en qué **meses** y a qué **hora** corres más.

⚠️ **Riesgo de lesión:** si tu carga de la semana sube **más de 30 %** frente a tu media y además tu ritmo **empeora**, te aviso (señal de fatiga). Ideal: subir ≤ 10 % por semana y ACWR entre 0.8 y 1.3.`,
  },
  {
    id: 'app-offline',
    category: 'app',
    title: 'Modo sin conexión y pendientes de subir',
    tags: ['sin conexion', 'offline', 'sin internet', 'sin datos', 'pendientes', 'subir', 'cola', 'sin señal'],
    questions: ['funciona sin internet', 'que pasa si me quedo sin datos', 'donde veo lo pendiente de subir'],
    answer: `📴 Si pierdes la señal, la carrera **sigue grabándose**: los puntos GPS se guardan en el celular y se suben solos al volver la conexión.

En **Tracking → Pendientes de subir** ves cuántos puntos faltan por carrera y puedes tocar **Subir ahora**.`,
  },
  {
    id: 'app-video-3d',
    category: 'app',
    title: 'Video del recorrido 3D para Reels/TikTok',
    tags: ['video', 'reels', 'tiktok', '3d', 'sobrevuelo', 'animacion', 'grabar', 'compartir video'],
    questions: ['como hago un video de mi carrera', 'puedo compartir un video en tiktok', 'video 3d'],
    answer: `🎬 En la **vista 3D** de una carrera toca **Video**: se abre el visor web y graba un **sobrevuelo vertical (9:16)** del recorrido con su relieve. Al terminar puedes **compartirlo** o **descargarlo** para subirlo a Reels, TikTok o Historias.`,
  },
  {
    id: 'app-coach',
    category: 'app',
    title: '¿Qué puede hacer el Coach?',
    tags: ['coach', 'chat', 'ayuda', 'que puedes hacer', 'preguntas', 'sin ia', 'modo offline', 'base de conocimiento'],
    questions: ['que puedes hacer', 'como funcionas', 'que te puedo preguntar', 'funcionas sin internet'],
    answer: `Puedo ayudarte con:
- 📊 **Tus datos:** pasos de hoy/semana, tu última carrera, tu mejor carrera, km del mes, racha del gimnasio, retos y nivel.
- 🧮 **Calculadoras:** ritmo ↔ tiempo, predicción de 5K/10K/21K/42K, IMC, agua diaria y calorías.
- 📚 **Base de conocimiento:** running, fuerza, nutrición, recuperación y cómo usar la app.
- 🤖 Con IA activada, respuestas personalizadas usando todo lo anterior como fuente.

Si la IA no está disponible, sigo respondiendo con la **base de conocimiento** (verás la etiqueta 📚).`,
  },
];
