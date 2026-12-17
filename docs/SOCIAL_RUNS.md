# Social runs cerca de ti

Lista de salidas grupales y carreras próximas, ordenadas por fecha y filtradas por distancia al usuario. Entradas: acceso directo **Social runs cerca** en Inicio y **Deportes → Correr con otros** (solo Correr y Trail).

## Fuente y reglas

Los datos vienen de [x1platano.com](https://x1platano.com), catálogo peruano de eventos deportivos. No hay acuerdo ni API pública: se leen sus páginas públicas.

- **Qué se guarda**: solo hechos (nombre, fecha, lugar, distancias, precio, organizador) y el enlace a la ficha. La descripción se usa en memoria para clasificar y no se guarda.
- **Qué no se copia**: textos propios (sus términos, § 17, los reservan) ni afiches o logos (son de cada organizador, § 7).
- **Crédito**: cada tarjeta enlaza a su ficha («Ver en x1Plátano») y la lista cierra con «Fuente: x1Plátano». No quitarlo.
- **robots.txt**: solo `/`, `/free`, `/sport/*`, `/city/*`, `/events/*` y el sitemap. Nunca `/api/`, `/calendar/`, `/search` ni las demás rutas bloqueadas.
- **Carga**: una petición por segundo, cada 12 h, y solo se releen las fichas nuevas o con `lastmod` más reciente.
- **Apagarlo**: `SOCIAL_RUNS_SYNC=off` en el backend. Para retirar lo ya guardado, vaciar la colección `socialruns`.

## Backend

| Pieza | Qué hace |
|---|---|
| `utils/socialRuns.js` | Lógica pura: lee el JSON-LD de la ficha, clasifica, ubica y filtra |
| `services/socialRunsSync.js` | Descarga y actualiza la copia en MongoDB |
| `models/SocialRun.js` | Colección; única por `{ source, externalId }` |
| `data/peruPlaces.js` | Centro de distritos y ciudades |
| `routes/socialRuns.js` | `GET /api/social-runs` |

`GET /api/social-runs?lat&lng&radiusKm&days&kind=social|race&free=1` → `{ runs, nearestKm, source, syncing }`. Sin `lat`/`lng` devuelve todo el Perú. `days` es 60 por defecto.

- **Ubicación**: pocas fichas traen coordenadas. El resto se ubica en el centro del distrito con `approx: true`, y la app muestra «a ~3 km». Si el lugar no está en `peruPlaces.js`, el evento solo sale en «Todo el Perú».
- **Social o carrera**: la fuente no lo separa de forma fiable. `classify` usa la categoría y palabras como «social run», «entrenamiento» o «fondo», así que puede equivocarse.
- **Sin hora**: un inicio a medianoche de Lima significa que la fuente no la indica (`allDay`).

## App

`lib/screens/run_features/social_runs_screen.dart` (pantalla) y `lib/utils/social_runs.dart` (modelo y etiquetas). La ubicación se envía redondeada a 2 decimales (~1 km). Sin permiso, se muestra todo el Perú.

## Tests

`backend/tests/socialRuns.test.js` y `app_pasos/test/social_runs_test.dart`.

Si la web cambia su estructura, el log muestra `[SocialRuns] Error sincronizando` y se conserva lo ya guardado.
