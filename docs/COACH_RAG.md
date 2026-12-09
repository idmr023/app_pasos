# Coach: RAG con base de conocimiento (funciona con y sin IA)

## Flujo (`backend/services/chatService.js` → `getCoachResponse`)

1. **Recuperar** (`retrieve`, nunca lanza):
   - `kb.detectIntent(texto)` → intención determinista o `null`.
   - `kb.resolveIntent(...)` → texto con el dato exacto (consulta MongoDB si hace falta).
   - `kb.search(texto)` → top-4 entradas de la base (BM25).
2. **Responder**:
   - `offline: true` (interruptor "Sin IA"), saludo/gracias, sin `GEMINI_API_KEY`
     o circuito abierto → `composeOfflineAnswer` (`mode: 'kb'`).
   - Si no, Gemini con el prompt de siempre + `buildRagContext` (dato calculado +
     fragmentos). Cualquier error de Gemini → respuesta de la base con `notice`.
3. Respuesta: `{ reply, mode, sources: [{id,title,category}], suggestions, notice }`.
   `ChatConversation.messages[]` guarda también `mode` y `sources`.

## Base de conocimiento (`backend/data/knowledgeBase.js`)

Cada entrada: `id`, `category`, `title`, `tags`, `questions`, `answer` (markdown
que se lee solo: sin IA ES la respuesta). Para mejorar aciertos agrega a
`tags`/`questions` cómo lo pregunta la gente; no hace falta tocar código.
Temas de salud: orientar y derivar, nunca diagnosticar.

## Búsqueda (`backend/services/knowledgeBase.js`)

- Normaliza acentos/ñ, quita stopwords, aplica `SYNONYMS` (trotar→correr,
  3d/relieve→tresd, borrar→eliminar…) y frases ambiguas (`PHRASES`: "¿qué como?"
  = comer) y un stemmer ligero.
- BM25 (k1 = 1,2, b = 0,75) con pesos por campo: título y tags ×3, preguntas ×2,
  respuesta ×1. `isConfident`: score ≥ 2,2 y cobertura ≥ 30 % de los términos.

## Intenciones

| Intención | Ejemplo | Fuente |
|---|---|---|
| `paceCalc` | "10 km en 55 min", "a 5:30 min/km cuánto tardo en 21K" | cálculo (2 de 3: distancia, tiempo, ritmo) |
| `predict` | "¿cuánto haría en 10K?", "si corro 5 km en 27 min…" | Riegel (exp. 1,06) con la marca dada o la mejor carrera ≥ 2 km de 120 días |
| `bmi`, `water`, `calories` | "mi IMC si peso 68 kg y mido 1,65" | texto o perfil (peso/altura) |
| `mySteps`, `lastRun`, `bestRun`, `myKm`, `myGym`, `myLevel`, `myChallenges` | "¿cuántos pasos llevo hoy?" | MongoDB |
| `greeting`, `thanks` | "hola" | respuesta fija (no gasta IA) |

Las de datos del usuario exigen primera persona (`mi`, `llevo`, `hice`…) para no
robar preguntas generales ("¿cuántos pasos debo dar al día?" va a la base).

Tests: `backend/tests/knowledgeBase.test.js`.
