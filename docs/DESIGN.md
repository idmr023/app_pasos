# Sistema de diseño

Estilo **duro y minimalista**: plano, sin adornos, con jerarquía tipográfica clara.
Todo sale de `lib/config/theme.dart` (`AppTheme`) y de las piezas de
`lib/widgets/ui_kit.dart`. No uses colores, radios ni fuentes sueltos.

## Reglas

| Tema | Regla |
|---|---|
| Color | Fondo `#0B0B0C`, superficies `surface`/`surfaceAlt`, bordes de 1 px (`border`). **Un solo acento**: `primary` naranja señal `#FF5A1F` (acción principal, selección, dato clave). `secondary` es la variante clara del acento. Verde/ámbar/rojo (`tertiary`/`gold`/`error`) solo con significado. |
| Forma | Esquinas rectas: `AppTheme.radius` = 4 (2 en chips y segmentos). Sin sombras, sin degradados, sin desenfoque. Paneles: `AppTheme.panel()`; destacado: `AppTheme.accentPanel()` (filo izquierdo, sin radio). |
| Tipografía | Empaquetada en `assets/fonts` (OFL): **Inter Tight** (texto, títulos con tracking negativo) y **JetBrains Mono** (etiquetas de sección y cifras de tabla, `AppTheme.mono()`). Cifras grandes con dígitos tabulares (`counterLarge/Medium`). Nada de `letterSpacing` ≥ 1: estira las letras. Botones en tipo oración ("Crear reto"), no en mayúsculas. |
| Botones | Primario `ElevatedButton`/`NeonButton` (bloque naranja, 46–54 px de alto); secundario `OutlinedButton` (borde fino); terciario `TextButton`. Sobre mapas y 3D: `MapPillButton` (tamaño de letra fijo, sin escalado del sistema). |
| Navegación | `NavigationBar` sin indicador; el ícono activo va en acento y la etiqueta en blanco. En escritorio (≥ 900 px), `DesktopSideNav`: mismo criterio + filo naranja de 2 px a la izquierda del destino activo (ver `docs/PANEL.md`). |

Texto mínimo: 12 px; 11 px solo en gráficas, tablas y celdas estrechas (PDF, imágenes exportadas y vista 3D aparte). Todo `IconButton` lleva `tooltip`: es lo que lee el lector de pantalla.

## Piezas (`ui_kit.dart`)

- `PageHeader(title, subtitle, actions)`: cabecera grande de cada pestaña.
- `SectionLabel('Entrenar', trailing:)`: etiqueta mono en mayúsculas.
- `RowGroup([NavRow(...)])`: lista agrupada con separadores (menús de Correr y Perfil).
- `StatBlock(value, unit, label)`: cifra con unidad.
- `MapPillButton`: botón compacto sobre mapas (Seguir, Repetir, Satélite, Ampliar).
- `pushScreen(context, screen)`: navegar con la transición del tema.

`TrackingViewSwitcher` (Mapa · Satélite · 3D · Seguir) es un control segmentado
propio: bloque oscuro, la vista activa en blanco, sin escalado de texto.

## Navegación (5 pestañas, `MainShell.tab*`)

| Pestaña | Contenido |
|---|---|
| **Inicio** (`HomeScreen`) | Saludo y fecha, coach compañero ("hoy toca"), accesos directos (salir a correr, social runs, crear portada: `HomeShortcuts`), pasos de hoy, pasos automáticos y retos de pasos. |
| **Correr** (`LiveHubScreen`) | Clima, pendientes de subir, plan de hoy; *Correr con otros* (social runs, clubes); *En vivo* (iniciar / seguir a un corredor); *Entrenar* (plan de carrera, entrenamiento, segmentos, zapatillas, seguridad SOS); *Mis carreras* + papelera. |
| **Gimnasio** (`GymScreen`) | Racha, nueva rutina, ejercicios, importar/exportar .csv, mis rutinas. |
| **Coach** (`ChatScreen`) | Chat IA/RAG y acceso al coach de maratón (perfil, check-in del domingo, bitácora). |
| **Perfil** (`MenuScreen`) | Identidad y nivel, liga; *Actividad* (estadísticas, progreso, rutas y portadas); *Comunidad* (amigos, clubes, retos); *Recompensas* (billetera, Sprint); *Cuenta*. |

El visor web (`backend/public/track.html`) sigue la misma línea: grises
neutros, acento `#FF5A1F`, esquinas de 2–4 px y la vista activa en blanco.
