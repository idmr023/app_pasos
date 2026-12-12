# Recorrido en 3D y vistas del tracking

## Vistas unificadas (corredor, espectador y visor web)

Las mismas cuatro vistas en todas partes, sin opciones de relleno:

| Vista | Qué muestra |
|---|---|
| **Mapa** | Mapa de calles 2D (OSM en la app, Esri World Street Map en la web). |
| **Satélite** | Mapa 2D con imagen satelital (Esri World Imagery). |
| **3D** | Maqueta con relieve real + satélite para girar/acercar con los dedos. |
| **Seguir** | Cámara detrás del corredor: en vivo va con la punta del recorrido; con la carrera terminada repite el recorrido de la salida a la meta. |

- App: `lib/models/tracking_view_mode.dart` (`map2d`, `satellite2d`, `terrain3d`, `follow3d`; se recuerda en SharedPreferences, el valor viejo `layers3d` cae en Mapa), `TrackingViewSwitcher` (solo iconos en < 330 px), `TrackingViewport` (2D = el mapa de cada pantalla; 3D/Seguir = `LiveFollow3DView`), `LiveTerrainController` (relieve que crece con la ruta en vivo). Corredor: `RunnerMapViews` (mapa embebido y pantalla completa); espectador: `TrackingSpectatorScreen`.
- La **vista por capas** (`ExplodedRouteView`) queda solo como extra dentro de `Route3DScreen` (botón "Vista por capas"); no está en el selector en vivo porque no aportaba al seguir una carrera.

## Cámara de seguimiento (app y web, misma lógica)

Antes la cámara miraba el rumbo de los próximos metros (punto a punto) y el zigzag
del GPS la hacía bambolear de lado a lado, además de ir muy lejos. Ahora:

- **Progreso por distancia** (no por punto GPS): `routePointAt` interpola la posición exacta a *m* metros.
- **Encuadre en metros**: `chaseCamera(..., viewMeters)`; el vuelo usa `flightPlanFor(m)` → 12–30 s (8 s + 0,8 s/km) y 450–2500 m de ancho a la vista; en vivo 420 m.
- **Rumbo de una ventana larga**: recta entre `back` (máx(80, 0,3·vista)) m atrás y `ahead` (máx(120, 0,6·vista)) m adelante; si casi no hay tramo (salida/meta) la ventana se triplica.
- **Giro limitado**: `followCamera` sigue el punto de mira rápido (1−e^(−5dt)), suaviza giro/zoom (1−e^(−2,2dt)) y nunca gira más de 0,8 rad/s.
- Tocar/arrastrar corta la cámara automática; "Seguir"/"Repetir" la vuelve a encender.

## Colores de la ruta

`RouteColorMode`: **Uniforme** (naranja, por defecto), **Ritmo** (verde = rápido → rojo = lento, p10–p90 de la carrera, ventana ±120 m; necesita horas de los puntos) y **Pendiente**. La leyenda solo aparece con colores. App: `RouteColorChip` + `RouteColorLegend` (`lib/widgets/route_color_controls.dart`); web: selector "Color:" (se recuerda en `localStorage.trackColor`).

## App (Flutter)

| Archivo | Qué hace |
|---|---|
| `lib/utils/terrain_3d.dart` | `TerrainLoader.load(ruta)`: recuadro cuadrado con margen, relieve AWS Terrain Tiles (*terrarium*, z ≤ 14, ≤ 9 teselas) y textura Esri World Imagery (z ≤ 17, ≤ 36 teselas, hasta 3072 px) recortada al recuadro. Caché en memoria. Mar (alturas < 0) = 0. Nunca lanza: sin red → plano y sin textura (`realElevation = false`). |
| `lib/widgets/route_3d_painter.dart` | `Scene3D` (malla n×n, ruta, pendientes, ritmos, desnivel) + `Route3DPainter`: proyección perspectiva propia (`project3D`), triángulos ordenados de atrás hacia adelante con `drawVertices`, paredes de "maqueta", ruta (`colorMode`, grosor según zoom), pines Salida/Meta, vuelo por distancia (`progress`). Cámara: `chaseCamera`, `flightPlanFor`, `followCamera`, `cameraConverged`, `zoomForMeters`. |
| `lib/widgets/live_follow_3d_view.dart` | Vista 3D/Seguir del tracking (corredor y espectador): en vivo sigue la punta; terminada repite el recorrido; botones "Seguir"/"Repetir", color y Relieve/Satélite. |
| `lib/services/route_3d_export.dart` | `renderRoute3DImage`: PNG fuera de pantalla. `story` 1080×1920 (fondo, métricas, perfil de elevación) y `sticker` 1080×1350 transparente; respeta el color elegido. |
| `lib/screens/tracking/route_3d_screen.dart` | Pantalla interactiva post-carrera: arrastrar = girar/inclinar, pellizcar = zoom/rotar, doble toque = centrar, exageración ×1–5, satélite/relieve, "Seguir" (vuelo), color, vista por capas, compartir (`share_plus`) o guardar en galería (`gal`). El enlace "Video para Reels" abre el visor web con `#video`. |

Entradas: `RunDetailScreen` ("Ver en 3D"), resumen al terminar la carrera
(corredor, con las horas de los puntos para el color por ritmo) y espectador.

## Web (`backend/public/track.html`)

- Selector **Mapa | Satélite | 3D | Seguir** sobre el mapa (también para invitados) y ⛶ pantalla completa. La vista 3D se dibuja **dentro** del recuadro del mapa: el chat y los ánimos siguen a la vista. Se recuerda en `localStorage.trackView`.
- three.js (importmap a unpkg): `PlaneGeometry` 128×128 con el relieve, textura satelital (si CORS lo permite; si no, colores por altura), paredes, ruta como `TubeGeometry` cuyo grosor se ajusta a la distancia de la cámara (fino de cerca, visible en la vista general), pines y corredor con tamaño fijo en pantalla, `OrbitControls` (se puede acercar hasta ver la calle).
- **En vivo**: la ruta 3D se actualiza como mucho cada 3 s; si el corredor sale del recuadro se rehace el terreno en segundo plano.
- **📸 Historia**: canvas 1080×1920 → `navigator.share` o descarga.
- **🎬 Video** (antes salían ~3 s): se genera **cuadro a cuadro** con WebCodecs (`VideoEncoder`, H.264; VP9 si no hay H.264) y `mp4-muxer` → `.mp4` de 720×1280 a 30 fps con todo el recorrido (duración del vuelo + alejamiento + métricas ≈ 17–35 s), aunque el celular sea lento. Sin WebCodecs: `MediaRecorder` con `captureStream(0)` + `requestFrame()` en tiempo real. `mp4-muxer` (MIT) está copiado en `backend/public/vendor/` y `server.js` lo sirve en `/vendor` (sin CDN).
- La CSP de `server.js` permite `https://s3.amazonaws.com` y `blob:` en `img-src`.

Atribución obligatoria visible: "Relieve: AWS Terrain Tiles · Imágenes © Esri".
Tests: `test/route_3d_test.dart`, `test/route_camera_test.dart`, `test/route_3d_screen_test.dart`, `test/tracking_view_mode_test.dart`, `test/live_terrain_controller_test.dart`, `test/exploded_route_view_test.dart`.
