# Recorrido en 3D

## App (Flutter)

| Archivo | Qué hace |
|---|---|
| `lib/utils/terrain_3d.dart` | `TerrainLoader.load(ruta)`: recuadro cuadrado con margen, relieve AWS Terrain Tiles (*terrarium*, z ≤ 14, ≤ 9 teselas) y textura Esri World Imagery (z ≤ 17, ≤ 25 teselas) recortada al recuadro. Caché en memoria. Mar (alturas < 0) = 0. Nunca lanza: sin red → plano y sin textura (`realElevation = false`). |
| `lib/widgets/route_3d_painter.dart` | `Scene3D` (malla n×n, ruta, pendientes, desnivel) + `Route3DPainter`: proyección perspectiva propia (`project3D`), triángulos ordenados de atrás hacia adelante con `drawVertices` (textura satelital × sombreado de relieve, o tinta hipsométrica), paredes de "maqueta", ruta coloreada por pendiente (`GradeColors`), pines Salida/Meta, vuelo (`progress`). Sin relieve usa la altitud GPS y dibuja una "cortina" bajo la ruta. |
| `lib/services/route_3d_export.dart` | `renderRoute3DImage`: PNG fuera de pantalla. `story` 1080×1920 (fondo, métricas, perfil de elevación) y `sticker` 1080×1350 transparente. |
| `lib/screens/tracking/route_3d_screen.dart` | Pantalla interactiva: arrastrar = girar/inclinar, pellizcar = zoom/rotar, doble toque = centrar, exageración ×1–5 (automática al abrir), satélite/relieve, vuelo, giro automático, compartir (`share_plus`) o guardar en galería (`gal`, álbum *App Pasos*). |

Entradas: `RunDetailScreen` (botón y acción "Ver en 3D"), resumen al terminar la
carrera (corredor) y banner "Carrera finalizada" del espectador.

## Web (`backend/public/track.html`)

Mismo concepto con three.js (importmap a unpkg): `PlaneGeometry` 128×128 con el
relieve, textura satelital (si CORS lo permite; si no, colores por altura),
paredes, ruta como `TubeGeometry` coloreada por pendiente, `OrbitControls`, vuelo
(`setDrawRange`) y botón "📸 Historia" (canvas 1080×1920 → `navigator.share` o
descarga). La CSP de `server.js` permite `https://s3.amazonaws.com` y `blob:` en
`img-src`.

Atribución obligatoria visible: "Relieve: AWS Terrain Tiles · Imágenes © Esri".
Tests: `test/route_3d_test.dart`, `test/route_3d_screen_test.dart`.
