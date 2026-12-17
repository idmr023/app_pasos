# Prompt: modos de vista en Tracking — 2D · 3D seguimiento · 3D por capas

> **Para usarlo:** abre el repo en VS Code y pídele a tu agente (Claude Code, Copilot, Cursor…):
> *"Lee `drafts/PROMPT_MODOS_VISTA_TRACKING.md` y ejecútalo fase por fase. Detente al final de cada fase con el resumen."*
> Todo lo que sigue va dirigido al agente.

---

## 0. Rol y reglas

Eres un desarrollador Flutter senior trabajando en **HybridPace** (`app_pasos/`, Flutter 3.44 / Dart 3.12, Provider).
Sigue `app_pasos/AGENTS.md` y `CONTRIBUTING_AI.md`:

- Trabaja **por fases** (sección 10). Cada fase debe ser un diff chico y revisable que compile por sí solo.
- Al cerrar cada fase corre `cd app_pasos && flutter analyze && flutter test`. Reporta archivos cambiados, verificación y riesgos.
- **No agregues paquetes** a `pubspec.yaml` ni actualices versiones. Todo se hace con lo que ya hay: `flutter_map`, `latlong2`, `provider`, `shared_preferences`, `http`.
- No toques la lógica de GPS, distancia, sockets ni backend. Esto es **solo presentación**.
- Textos de UI en español, con el estilo del resto de la app (`AppTheme`, tema oscuro).
- Si algo es ambiguo, toma la opción más pequeña y razonable y dilo en el resumen. Pregunta antes de tocar `backend/`.
- No rompas los tests existentes, en especial `test/route_3d_screen_test.dart` y `test/route_3d_test.dart`.

## 1. Objetivo

Hoy el tracking en vivo solo se ve en un mapa 2D. La vista 3D (`Route3DScreen`) solo existe al terminar la carrera.
Queremos un **selector de vista con tres modos**, disponible para **corredor y espectador**, en vivo y con la carrera terminada:

| Modo | Etiqueta | Ícono | Qué muestra |
|---|---|---|---|
| `map2d` | **2D** | `Icons.map_outlined` | El mapa actual (flutter_map), sin cambios. |
| `follow3d` | **3D** | `Icons.threed_rotation` | Terreno real en 3D con la cámara detrás del corredor, siguiéndolo en vivo. |
| `layers3d` | **Capas** | `Icons.layers_outlined` | "Vista explotada": el relieve cortado en bandas de curvas de nivel que se separan en 3D, con la ruta encima de cada banda y tarjetas de datos flotando. Son widgets reales, así que se pueden tocar. |

El modo **Capas** se inspira en un demo web de "exploded view". No se usa HTML-in-Canvas, que es una API experimental de Chrome y no sirve en celulares. Se replica con transformaciones 3D de Flutter (`Transform` + `Matrix4` con perspectiva). Funciona en Android, iOS, web y escritorio.

## 2. Lo que ya existe (reutilízalo, no lo dupliques)

| Archivo | Para qué sirve aquí |
|---|---|
| `lib/utils/terrain_3d.dart` | `TerrainLoader.load(ruta, gridSize, withTexture)` descarga el relieve AWS Terrain Tiles y el satélite Esri. Nunca lanza: sin red devuelve terreno plano con `realElevation = false`. `Terrain3D.heights` es una malla n×n con la fila 0 al norte. `squareBoundsFor(...)`. |
| `lib/widgets/route_3d_painter.dart` | `Scene3D.build(terrain, puntos, gpsAltitudes:)` da la ruta normalizada (`rx`, `ry` de −1 a 1, `ry` positivo al norte), `routeHeightsAbs`, `routeCumMeters`, `routeColors` por pendiente, `gain`, `min/maxAltitude` y `autoExaggeration`. También están `Route3DPainter`, `Camera3D`, `chaseCamera(scene, progress, exaggeration:)` y `GradeColors`. |
| `lib/screens/tracking/route_3d_screen.dart` | Vista 3D de una carrera terminada (vuelo, compartir historia o sticker). |
| `lib/services/route_3d_export.dart` | `Route3DStats(title, date, distanceKm, duration)` con `paceMinPerKm`. |
| `lib/utils/run_analysis.dart` | `formatPace`, `formatRunDuration`. |
| `lib/widgets/runner_route_map.dart` | Mapa 2D del corredor: ruta .gpx, recorrido, posición, seguir y rumbo arriba. |
| `lib/screens/tracking/tracking_runner_screen.dart` | Pantalla del corredor. El mapa va dentro de `SizedBox(height: mapHeight)` (cerca de la línea 857). También están `_FullRunnerMapScreen` (línea ~1181) y el resumen final con "Ver en 3D". |
| `lib/screens/tracking/tracking_spectator_screen.dart` | Pantalla del espectador: `FlutterMap` a pantalla completa (`Positioned.fill`), tarjeta de métricas arriba, chat abajo (alto 310), banner "Carrera finalizada" con "Resumen" y "3D". |
| `lib/providers/tracking_provider.dart` | `routePoints` (List<LatLng>), `locations` (mapas con `latitude`, `longitude`, `timestamp` y a veces `altitude`, `pace`), `currentDistance` (km), `currentRunnerLocation`, `elapsedTime` (corredor), `finishedSessionSummary` (`startedAt`, `runnerName`…), `trackingStopped`, `plannedRoutePoints`. |
| `docs/ROUTE_3D.md` | Documentación de la vista 3D: actualízala al final. |

## 3. Archivos que ya vienen listos (no los reescribas)

- **`lib/utils/contour_bands.dart`**: curvas de nivel por *marching squares* sobre `Terrain3D.heights`.
  - `ContourBands.fromGrid(heights, n, {maxBands = 12, smoothPasses = 1})` suaviza 3×3, elige una separación redonda (1, 2, 2.5, 5, 10, 20… m) y devuelve `levels`, `rings` (anillos cerrados en coordenadas 0–1, x de oeste a este, y de norte a sur; se rellenan con even-odd), `bandOf(h)`, `heightAtUnit(ux, uy)` y `bandAtUnit(ux, uy)`.
  - Sin relieve devuelve `ContourBands.flat(base:)` con `count == 0`.
  - También trae `isoRings`, `ringArea`, `sampleGridUnit` y `boxBlur3`.
- **`test/contour_bands_test.dart`**: cono, rampa que sigue fuera del recuadro, cráter con hueco, pasos, terreno plano y ruido. El algoritmo se validó con un port 1:1 en JS: áreas exactas, todo anillo cierra y cada arista de corte tiene grado 2.

Fase 1 solo confirma que compilan y pasan.

## 4. Arquitectura

Crea estas piezas nuevas. Los nombres son sugeridos; respeta las convenciones del repo.

1. **`lib/models/tracking_view_mode.dart`**
   - `enum TrackingViewMode { map2d, follow3d, layers3d }` con `label` e `icon`.
   - Guarda y lee el último modo con `SharedPreferences`, una clave por rol: `tracking_view_mode_runner` y `tracking_view_mode_spectator`. Por defecto es `map2d`.

2. **`lib/widgets/tracking_view_switcher.dart`**
   - `SegmentedButton<TrackingViewMode>` compacto (`VisualDensity.compact`, ícono + etiqueta corta) sobre fondo `AppTheme.surface` con alpha 0.92.
   - Si el ancho es menor de 260 px muestra solo íconos con `tooltip`.

3. **`lib/services/live_terrain_controller.dart`** (`ChangeNotifier`)
   - `update(List<LatLng> pts, List<double?> alts)`:
     - Con menos de 2 puntos queda en estado "esperando".
     - Si no hay terreno, o si el último punto salió del 80 % interior del recuadro actual, (re)carga con `TerrainLoader.load`. Usa un recuadro más holgado para vivo: agrega a `TerrainLoader.load` los parámetros opcionales `padding` y `minSpanMeters` y pásalos a `squareBoundsFor`. Usa `padding: 0.6` y `minSpanMeters: 1500` en vivo; por defecto quedan los valores actuales.
     - Reconstruye `Scene3D` solo si cambió la firma de la ruta (largo + último punto). Hazlo **como máximo cada 2 s**: si llegan puntos antes, programa un rebuild al vencer el plazo.
     - `ContourBands` se calcula **una vez por terreno**.
   - Expone `terrain`, `scene`, `bands`, `loading` y `error`. Libera la textura en `dispose()`.
   - El parámetro `withTexture` es `true` para `follow3d` y `false` si solo se usa `layers3d`.

4. **`lib/widgets/tracking_viewport.dart`**: dado un `mode`, un snapshot y el controller, dibuja:
   - `map2d`: el widget 2D que le pase la pantalla (en el corredor `RunnerRouteMap`, en el espectador su `FlutterMap`). **Sin modificarlo.**
   - `follow3d`: `LiveFollow3DView` (sección 6).
   - `layers3d`: `ExplodedRouteView` (sección 7).
   - Mientras carga el terreno, muestra "Construyendo el terreno…". Si falla, muestra un aviso y un botón para volver a 2D.

5. **Snapshot de datos.** Crea un objeto inmutable `LiveRouteSnapshot` con:
   - `points`, `altitudes`, `distanceKm`, `elapsed`, `paceMinPerKm`, `isLive`, `title`, `isRunnerSelf`.
   - Constructores `LiveRouteSnapshot.runner(TrackingProvider)` y `.spectator(TrackingProvider)`.
   - Corredor: `elapsedTime`. Espectador: `now − startedAt` de `finishedSessionSummary`, actualizado cada 1 s con un `Timer` solo mientras `isLive`.
   - Saca `points` y `altitudes` del **mismo** filtro de `locations`, para que queden alineados.

## 5. Vista 2D

Queda igual. Solo se agrega el selector encima.

## 6. Vista 3D seguimiento (`lib/widgets/live_follow_3d_view.dart`)

- Usa `Route3DPainter(scene, camera, exaggeration: scene.autoExaggeration, progress: 1, satellite: terrain.texture != null)`.
- **Cámara**: el objetivo es `chaseCamera(scene, 1.0, exaggeration: …, zoom: 2.2, pitch: 1.05)`, que mira al último punto con el rumbo de los últimos metros.
  - Suaviza con un `Ticker` que **solo corre mientras converge**: `a = 1 − exp(−dt·4)` para el punto de mira y `1 − exp(−dt·2)` para el yaw (usa `Camera3D.lerp`). Cuando llega, `stop()`. No dejes un ticker permanente (batería del corredor).
  - Gestos como en `Route3DScreen`: arrastrar gira e inclina, pellizcar hace zoom. Al tocar, se **apaga el seguimiento** y aparece un botón flotante "Seguir" (`Icons.my_location`) que lo reactiva.
  - Con la carrera terminada (`!isLive`), abre en la vista general (`const Camera3D()`), sin seguir.
- **Overlay**: chips de distancia, tiempo, ritmo y desnivel (+m) como en `Route3DScreen._chip`. Agrega un pin pulsante "Tú" (corredor) o "Ahora" (espectador) en la posición actual. Proyéctalo con la función pública `project3D` usando los mismos números que `Route3DPainter.paint`: `cx = w/2`, `cy = h·0.54` (`centerYFactor`), `scale = min(w,h)·0.40·camera.zoom` y `z = rh[i]·metersToUnit·exaggeration`. El painter ya dibuja Salida y Meta (`showLabels`); en vivo no debe dibujar "Meta" en el último punto (agrega un flag `showFinish`).
- **Modo compacto** (alto disponible < 380 px, el mapa embebido del corredor): sin chips, solo la escena, el pin y un botón "Ampliar" que abre la vista a pantalla completa.
- Sin relieve (`realElevation == false`): muestra el aviso que ya usa `Route3DScreen`.
- Atribución visible: "Relieve: AWS Terrain Tiles · Imágenes © Esri".

## 7. Vista 3D por capas (`lib/widgets/exploded_route_view.dart`)

### 7.1 API

```dart
class ExplodedRouteView extends StatefulWidget {
  final Scene3D scene;
  final ContourBands bands;      // del LiveTerrainController o calculadas una vez
  final Route3DStats stats;
  final bool live;               // pin "Ahora"/"Tú" + insignia EN VIVO
  final String nowLabel;         // 'Ahora' (espectador) o 'Tú' (corredor)
  final bool compact;            // sin tarjetas (mapa embebido del corredor)
  final bool startAssembled;     // abre plana y se "desarma" sola a los 350 ms
}
```

### 7.2 Idea

Una "página" plana con el mapa topográfico y tres tarjetas. Al desarmar, cada pieza es una **capa** que sube en Z: la base, cada banda de curva de nivel y las tarjetas. El fondo de cada tarjeta y su contenido son capas separadas; el contenido flota sobre su fondo. Todo se ve con una cámara en perspectiva que se gira arrastrando.

### 7.3 Página (coordenadas lógicas, `S = 340`)

- **Vertical** (ancho de vista ≤ 1,15 × alto): el mapa va en `(0, 0, S, S)`. Debajo, desde `y = S + 16`, van las tarjetas a ancho `S` con altos `[100, 118, 72]` y separación 12.
- **Horizontal**: el mapa va a la izquierda. Las tarjetas van en una columna en `x = S + 18`, con ancho 300 y centradas en vertical.
- **Hoja de papel**: rectángulo de la página inflado 14 px, color `AppTheme.surfaceAlt`, radio 18, borde `white` con alpha 0.06.
- `compact: true` deja solo el mapa (página `S × S`).

### 7.4 Capas, alturas y orden

- `K = bands.count` y `gap = clamp(0.30·S / max(K,1), 7, 18)`.
- `t ∈ [0,1]` es "cuánto está desarmada".
- `zBanda(k) = t · k · gap` y `topZ = K · gap`.

| id (ValueKey) | z | orden si empatan |
|---|---|---|
| `sheet` | 0 | 0 |
| `shadow$i` (sombra difusa bajo cada tarjeta: `BoxShadow`, alpha 0.45·t, blur 24·t) | 0 | 0.5 |
| `band0` (cuadrado completo, `RRect` de radio 6) | 0 | 1 |
| `wall$k` (misma forma que la banda k, color oscurecido 38 %) | `zBanda(k) − min(6, gap)·t` | 2k |
| `band$k` | `zBanda(k)` | 2k+1 |
| `card$i` (fondo) | `t·(26 + 12·i)` | 100+2i |
| `content$i` | `z(card$i) + t·16` | 101+2i |

La capa `wall` da el efecto de grosor de cartón: asoma bajo el borde de cada banda cuando se inclina.

**Orden de pintado:** ordena por `z` y, si empatan, por `orden`. Como todas las capas son planos horizontales y la cámara queda por encima de todas, el orden ascendente por z siempre es correcto (no hace falta z-buffer). Pinta cada capa como hija con `ValueKey(id)` de un `Stack`, así Flutter **mueve** los elementos al reordenar en vez de reconstruirlos.

### 7.5 Cámara (`Transform` por capa)

```dart
Matrix4 camera(Size view, Size page) {
  final fit = math.max(0.05, math.min((view.width - 28) / page.width, (view.height - 28) / page.height));
  final k = fit * (1 + 0.22 * math.sin(tilt)) * zoom;          // inclinada se acorta: acercar un poco
  final focal = 1.7 * math.max(view.width, view.height);
  final pivotZ = t * topZ * 0.4;
  return Matrix4.translationValues(view.width / 2, view.height / 2, 0)
    ..multiply(Matrix4.identity()..setEntry(3, 2, -1 / focal))  // perspectiva: +z hacia el ojo
    ..multiply(Matrix4.rotationX(tilt))                          // 0 = cenital
    ..multiply(Matrix4.rotationZ(yaw))
    ..multiply(Matrix4.diagonal3Values(k, k, k))
    ..multiply(Matrix4.translationValues(-page.width / 2, -page.height / 2, -pivotZ));
}
// Cada capa:  Positioned(key: ValueKey(id), left: 0, top: 0, width: w, height: h,
//   child: Transform(transform: cam.clone()..multiply(Matrix4.translationValues(x, y, z)), child: ...))
```

- Usa solo constructores (`translationValues`, `rotationX/Z`, `diagonal3Values`) y `multiply`. **No uses** `translate()` ni `scale()`: están deprecados en vector_math 2.2.0. El repo ya usa `scaleByDouble`.
- Límites: `tilt ∈ [0, 1.2]` y `zoom ∈ [0.6, 2.2]`. Así ningún punto queda detrás del ojo (w > 0).
- Vista **armada** (t = 0): `yaw 0, tilt 0, zoom 1`. Se ve como una página normal.
- Vista **desarmada** (t = 1): `yaw −0.55, tilt 0.98`.
- Al fijar un yaw objetivo, usa el ángulo equivalente más cercano al actual para que no dé vueltas.
- **Animación**: un `Ticker` con suavizado exponencial (`a = 1 − exp(−dt·6.5)`) para `t`, `yaw`, `tilt` y `zoom` hacia sus objetivos. Se detiene al converger (diferencia < 1e-4).

### 7.6 Rendimiento y toques

- Cada capa decorativa va en `IgnorePointer(child: RepaintBoundary(child: CustomPaint(...)))`. Así girar solo cambia matrices y no se vuelven a pintar los paths. Ojo: `CustomPaint` sin `hitTest` se "come" los toques; por eso va el `IgnorePointer`.
- Arma los `Path` de las bandas y de la ruta **una sola vez** por escena, terreno y paleta, y guárdalos.
- El contenido de cada tarjeta va dentro de `Material(type: MaterialType.transparency)`. Si no, las salpicaduras de `InkWell` se pintan en el `Material` del Scaffold, debajo de las capas.
- El contenido de cada tarjeta va en `FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.topLeft, child: SizedBox(width: w, child: Column(mainAxisSize: MainAxisSize.min, ...)))`. Así no hay *RenderFlex overflow* con textos grandes ni en los tests.
- Gestos: `GestureDetector(behavior: opaque, onScaleStart/Update)` envuelve el `Stack`.
  - Un dedo: `yaw −= dx·0.008` y `tilt −= dy·0.005`.
  - Dos dedos: `zoom = zoom0·scale` y `yaw = yaw0 + rotation`.
  - Rueda del mouse (`Listener.onPointerSignal`, `PointerScrollEvent`): `tObjetivo += dy·0.0012`.
  - **No uses `onDoubleTap`**: retiene la arena y los botones de las tarjetas responderían con 300 ms de retraso.
- Flutter hace bien el hit-test a través de `Transform` con perspectiva (`removePerspectiveTransform`), así que los botones y arrastres dentro de las tarjetas funcionan girados.

### 7.7 Bandas y ruta

- Pasa de coordenadas de `Scene3D` a 0–1: `ux = (rx + 1) / 2` y `uy = (1 − ry) / 2`. En la capa se dibuja como `Offset(ux·S, uy·S)`.
- Relleno de la banda: anillos de `bands.rings[k−1]` con `PathFillType.evenOdd`. Suaviza con curvas cuadráticas entre puntos medios (`quadraticBezierTo(p_i, mid(p_i, p_i+1))`). Recorta todo con `clipRRect` del cuadrado (radio 6).
- Borde de la banda: trazo 0,9 px con su color oscurecido 22 %.
- **Ruta por banda**: el segmento `i → i+1` se dibuja en la banda `bands.bandAtUnit(punto medio)`. Así la ruta "sube los escalones" y se corta entre capas al separar, igual que en el demo.
  - Agrupa los segmentos consecutivos de igual banda y color en un mismo `Path`.
  - Por banda: primero el borde de todos sus tramos (`#0B1022` alpha 0.6, ancho 5,2, extremos redondos) y después cada color de `scene.routeColors` (ancho 3).
- Paletas (de la base a la cumbre, interpola con `Color.lerp` según `k/K`):
  - **Nieve** (por defecto): `#2E3B55 #55688A #8DA0BD #BCCADB #DDE5EF #F6F8FB`
  - **Verano**: `#4F7A55 #80AC7C #9EC082 #C2CE94 #CEC4A0 #BEB8AC #C6C3BE #E4E4E2 #F8F9FA`
- Sin relieve (`!terrain.realElevation`): `ContourBands.flat`. Queda la base con la ruta y un aviso "Sin relieve real: la maqueta queda plana".

### 7.8 Pines (siempre de frente a la cámara)

- Proyecta el punto de página `(mapX + ux·S, mapY + uy·S, zBanda(banda del punto) + 0.5)` con la matriz de la cámara. Calcula `x/w` e `y/w` desde `storage` y descarta los puntos con `w ≤ 0.05` o fuera de pantalla.
- Pinta los pines **después** de las capas, como `Positioned` en pantalla con `IgnorePointer`. Ordénalos de lejos a cerca (mayor `w` primero). Cada uno lleva una etiqueta blanca redondeada, un palito de 12 px y un punto.
- Pines:
  - **A Salida** (índice 0).
  - **B Cumbre**: el máximo de `routeHeightsAbs`. Solo si `max − min ≥ 3 m`.
  - **C**: "Meta" si la carrera terminó. Si es en vivo, "Ahora" o "Tú", con un anillo que pulsa (su propio `AnimationController.repeat()`).
- Etiqueta: `"Salida · 152 m"` y, en vivo, `"Ahora · 3.42 km"`.
- Marcador de recorrido (*scrub*): un punto naranja (`AppTheme.secondary`) con la etiqueta `"km 2.4 · 154 m"` cuando el usuario recorre el perfil.

### 7.9 Tarjetas (widgets reales)

1. **Resumen**:
   - Fila 1: título (w800, 15, una línea), la insignia **EN VIVO** si `live` (píldora roja con punto pulsante) y un botón paleta (`Icons.palette_outlined`, 30×30) que alterna Nieve y Verano.
   - Fila 2: "Curvas cada 10 m · 140–212 m" (10,5, white54).
   - Fila 3: cuatro métricas (valor w800 17 en `FittedBox` y rótulo en mayúsculas 9,5): Distancia km, Tiempo, Ritmo /km y Desnivel +m.
2. **Perfil de elevación**:
   - Rótulo arriba a la izquierda. A la derecha, la etiqueta del scrub o "Desliza para recorrer".
   - `CustomPaint` de 58 px con área y línea, marcas A, B y C, y línea vertical del scrub.
   - `GestureDetector(onTapDown, onHorizontalDragUpdate)` mueve el scrub (`fracción = localPosition.dx / anchoInterior`). El arrastre horizontal le gana al de girar la escena.
3. **Puntos**: tres botones `InkWell` (A Salida, B Cumbre, C Meta/Ahora) con letra en círculo naranja, nombre y altura. Al tocar uno, el scrub va a ese punto y su pin se resalta.

### 7.10 Controles fuera del 3D (barra inferior, como en `Route3DScreen._controls`)

- `FilledButton.icon` "Desarmar" / "Armar".
- `Slider` "Separación" ligado a `tObjetivo`. Al pasar de 0 a > 0.02 con la cámara plana, mueve la cámara a la pose desarmada.
- `IconButton` "Restablecer vista".
- Texto de ayuda (10 px): "Arrastra para girar · pellizca para acercar · rueda o deslizador para separar".
- En `compact` no hay barra. Solo hay un botón chico "Desarmar/Armar" y "Ampliar".

### 7.11 En vivo

- `didUpdateWidget`: si cambió `scene`, rehace la geometría de la ruta. Si cambió `bands` (terreno recargado), rehace todo. Si solo cambiaron `stats`, reconstruye las tarjetas.
- Si el usuario no está recorriendo el perfil, el pin C sigue al último punto.

## 8. Integración por pantalla

**Espectador** (`tracking_spectator_screen.dart`):
- Pon el selector arriba a la izquierda, debajo de la tarjeta de métricas (respeta el desplazamiento cuando `trackingStopped`). En los modos 3D, `Positioned.fill` pasa a ser `TrackingViewport`.
- El chat, los power-ups, los banners y SOS quedan iguales y **encima**. Deja un margen inferior de 310 px para que el panel de chat no tape la escena: el viewport ocupa el área visible.
- El botón "3D" del banner de carrera finalizada sigue abriendo `Route3DScreen`, que ahora tiene "Capas".

**Corredor** (`tracking_runner_screen.dart`):
- En el mapa embebido (`SizedBox(height: mapHeight)`) pon el selector en una esquina. `follow3d` y `layers3d` usan **modo compacto**. "Ampliar" abre `_FullRunnerMapScreen`, que también tiene el selector y la vista completa.
- La vista nunca debe frenar el tracking: el GPS y el uploader no dependen de ella.
- Si la carga del terreno falla sin red, vuelve a 2D con un `SnackBar`.
- En la vista del corredor, el pin actual dice **"Tú"**.

**`Route3DScreen`**:
- Agrega un parámetro `initialMode` (por defecto el comportamiento actual).
- Agrega una acción en el `AppBar` con `Icons.layers_outlined` y tooltip "Capas". Cambia el cuerpo a `ExplodedRouteView` con la `Scene3D` ya cargada y bandas calculadas una vez.
- Al entrar a Capas, detén el vuelo y el giro automático. Al volver, todo sigue como antes.
- `test/route_3d_screen_test.dart` debe seguir pasando sin cambios.

Recuerda el último modo por rol (sección 4.1).

## 9. Tests a agregar

- `test/contour_bands_test.dart` (ya existe).
- `test/exploded_route_view_test.dart`:
  - Arma un `Terrain3D` sintético (cono, `n: 48`, `TerrainBounds` alrededor de Lima, `realElevation: true`), una ruta que sube la ladera y `Scene3D.build`.
  - Verifica que se vean "Distancia", "Salida", "Desarmar" o "Armar".
  - Al tocar el botón, el texto cambia.
  - Un `drag` sobre el viewport no lanza excepción.
  - Al tocar el botón "B" el scrub se mueve (aparece `km`).
  - Con `compact: true` no hay tarjetas.
  - **No uses `pumpAndSettle`**: hay animaciones que se repiten. Usa `pump(Duration)`.
  - Al final, `pumpWidget(SizedBox())` para cerrar los tickers.
- `test/live_terrain_controller_test.dart`:
  - En `flutter_test` la red falla, así que el terreno sale plano.
  - Prueba que con 2 o más puntos se construya `scene`.
  - Prueba que un punto lejano dispare una recarga.
  - Prueba el throttle de 2 s. Para eso, el controller recibe un reloj inyectable (`DateTime Function() now`) y un `Duration throttle`.
- `test/tracking_view_mode_test.dart`: guardar y leer el modo con `SharedPreferences.setMockInitialValues`.

## 10. Fases (detente al final de cada una)

1. **Base**: confirma que compilan `contour_bands.dart` y su test. Agrega `padding` y `minSpanMeters` opcionales a `TerrainLoader.load` sin cambiar los valores por defecto.
2. **Capas (estático)**: `ExplodedRouteView` completo con su test. Conéctalo a `Route3DScreen` (acción "Capas").
3. **Infraestructura en vivo**: `TrackingViewMode`, `TrackingViewSwitcher`, `LiveRouteSnapshot`, `LiveTerrainController` y `TrackingViewport`, con sus tests.
4. **3D seguimiento**: `LiveFollow3DView`, incluido el modo compacto.
5. **Espectador**: integra el selector y los tres modos.
6. **Corredor**: integra el mapa embebido y `_FullRunnerMapScreen`.
7. **Docs**: actualiza `docs/ROUTE_3D.md` con una sección "Modos de vista" y "Capas", y el párrafo de Tracking en `AGENTS.md` (raíz).

## 11. Criterios de aceptación

- [ ] El corredor y el espectador pueden cambiar entre 2D, 3D y Capas en vivo y con la carrera terminada. El modo se recuerda.
- [ ] En 3D seguimiento la cámara sigue al corredor con suavidad. Al tocar se detiene y "Seguir" la reactiva.
- [ ] En Capas, al abrir, la página plana se desarma sola. "Armar" la vuelve plana y cenital.
- [ ] En Capas se gira arrastrando, se hace zoom pellizcando y se separa con el deslizador o la rueda.
- [ ] En Capas, las tarjetas (paleta, perfil y puntos) responden al toque aunque estén giradas.
- [ ] La ruta va pintada por pendiente sobre su banda, y las bandas coinciden con el relieve real.
- [ ] En vivo, el pin "Ahora"/"Tú" y las métricas se actualizan sin parpadeos. El terreno se recarga solo si el corredor sale del recuadro.
- [ ] Sin red no se rompe nada: el terreno queda plano, aparece el aviso y se puede volver a 2D.
- [ ] Ninguna vista deja un ticker corriendo sin necesidad.
- [ ] La atribución "Relieve: AWS Terrain Tiles · Imágenes © Esri" se ve en los modos 3D.
- [ ] `flutter analyze` queda sin errores nuevos y `flutter test` pasa completo.

## 12. Trampas conocidas

- **vector_math 2.2.0**: `Matrix4.translate()` y `scale()` están deprecados. Usa constructores, `translateByDouble` o `scaleByDouble`.
- La perspectiva con `setEntry(3, 2, −1/focal)` hace que `+z` vaya hacia el ojo y que `rotationX(tilt)` aleje el norte. No inviertas los signos o las capas altas se verán más chicas.
- Las capas sin `ValueKey` se reconstruyen al reordenarse, y se pierde el estado y el raster cacheado.
- `CustomPaint` sin `IgnorePointer` gana el hit-test aunque sea transparente.
- `InkWell` dentro de un `Transform` necesita su propio `Material` transparente.
- Una `Column` en un alto fijo desborda con texto grande; por eso va el `FittedBox`.
- `TrackingProvider` notifica con cada mensaje de chat. Reconstruye `Scene3D` solo cuando cambia la firma de la ruta.
- `_locations` se "adelgaza" pasados 6000 puntos, así que el largo puede bajar. La firma debe usar largo + último punto.
- En los tests `flutter_test` bloquea la red. `TerrainLoader` devuelve terreno plano: es el camino "sin conexión" y debe verse bien.

## 13. Opcional (pregunta antes): visor web `backend/public/track.html`

Muchos espectadores entran por el link `/track/CODE` en el navegador. Si se aprueba, agrega los mismos tres modos ahí, con el three.js que ya carga la página:
- **2D**: Leaflet, como está.
- **3D seguimiento**: la escena 3D actual con `chasePose` en el último punto, actualizada con `locationUpdate`.
- **Capas**: bandas extruidas con `THREE.Shape` y `ExtrudeGeometry` desde las mismas curvas de nivel (porta `isoRings` a JS), separadas en `y` según un deslizador.

No uses HTML-in-Canvas.
