# Plan de negocio

Documento vivo. Las cifras de precios, costos y conversión son **hipótesis
para validar** con corredores y coaches reales antes de cobrar (ver
"Validación"). Las ideas de producto que salen de aquí están en
[`IMPLEMENTACIONES_FUTURAS.md`](IMPLEMENTACIONES_FUTURAS.md).

## 1. Resumen

- **Para corredores (gratis):** la app que **acompaña** a Strava o Garmin, no
  la que los reemplaza. Toma tus carreras (de la app, de Strava o de un GPX) y
  las convierte en **diseños para compartir** mucho más vistosos que lo plano
  de siempre. Además da **entrenamiento de calidad gratis**: plan de carrera
  con ritmos, gym con progresión de cargas y coach que te acompaña.
- **Para coaches (de pago):** un sistema profesional para llevar a sus
  atletas (planes, cumplimiento, comentarios, ritmos, reportes, salidas y
  eventos) a un **precio pensado para el Perú**, en soles.
- **Cómo gana dinero:** suscripción mensual de los coaches (y clubes). Los
  corredores nunca pagan por lo esencial.

## 2. El problema

| Quién | Qué le pasa hoy |
|---|---|
| Corredor recreativo | Graba con Strava o su reloj, pero lo que comparte se ve igual que lo de todos. Los planes de entrenamiento buenos suelen ser de pago o genéricos. Si además va al gym, lleva la carrera en una app y las pesas en otra (o en el cuaderno). |
| Corredor que también hace fuerza ("híbrido") | Nadie le cruza las dos cosas: hace pierna pesada el día antes de las series y no sabe por qué le fue mal. |
| Coach de running | Lleva a sus alumnos por WhatsApp + Excel/PDF, o paga herramientas en dólares pensadas para otro mercado. Pierde horas revisando quién entrenó y quién no. |
| Club / grupo de running | Organiza salidas e inscripciones a mano (formularios, Yape, listas en papel). |

## 3. Propuesta de valor y posicionamiento

**Frase:** *"Tu entrenamiento, bien diseñado. Gratis para correr, profesional
para tu coach."*

| Segmento | Promesa | Por qué nosotros |
|---|---|---|
| Corredor | Lo que compartes se ve espectacular y entrenas con un plan de verdad, gratis | Vista 3D con relieve real, video vertical para Reels, portadas, medallas, plan con ritmos VDOT, gym con progresión de cargas |
| Corredor híbrido | La única app que junta carrera y fuerza en un mismo plan | Plan de carrera con días de gym + motor de progresión de cargas + carga semanal combinada |
| Coach | Ahorra horas y se ve profesional ante sus alumnos | Panel con cumplimiento, comentarios por sesión, ritmos por atleta, plantillas, reportes PDF/Excel, importación con IA |
| Club | Salidas e inscripciones sin papel | Salidas recurrentes con check-in, eventos con link público, Yape/Plin, dorsales, QR, resultados |

**Qué NO somos:** un reemplazo del reloj ni de Strava para grabar. Nos
conectamos a ellos (sincronización con Strava, subir GPX y, a futuro, Health
Connect / Apple Salud).

## 4. Clientes

1. **Corredores recreativos en Perú (Lima primero)**, de 20 a 45 años,
   activos en Instagram/TikTok. Usuarios gratis: son la comunidad y la
   publicidad.
2. **Coaches independientes de running** con 5–60 alumnos. **Pagan.**
3. **Clubes y grupos de running** (y "run clubs" de marcas o gimnasios).
   **Pagan** un plan de club.
4. **A futuro: empresas** (programas de bienestar con retos internos).
   Ver la sección 11.

## 5. Modelo de ingresos

### 5.1 Opciones evaluadas

| Modelo | A favor | En contra | Decisión |
|---|---|---|---|
| Por alumno (S/ X por atleta) | Paga más quien gana más | El coach siente que crecer lo castiga; el monto cambia cada mes | ❌ como modelo principal |
| Precio fijo único | Muy simple | El coach con 5 alumnos paga igual que el de 100 | ❌ |
| **Planes por tramos de atletas** | Predecible, crece con el coach, fácil de explicar | Hay que elegir bien los cortes | ✅ **principal** |
| Comisión por cobros dentro de la app | Solo ganamos si el coach gana | Requiere pasarela de pagos (S11) | ✅ **complemento, más adelante** |
| Publicidad a corredores | Ingreso sin cobrar | Ensucia el diseño, que es nuestro diferencial | ❌ |
| Premium para corredores | Ingreso extra | Rompe el mensaje "gratis y de calidad" | ⏸️ solo cosméticos opcionales (ver 5.4) |

### 5.2 Planes para coaches (hipótesis de precios, en soles, mensual)

| Plan | Precio | Atletas | Incluye |
|---|---|---|---|
| **Gratis** | S/ 0 | hasta 5 | Panel del coach, 1 grupo, plan del grupo, cumplimiento, comentarios |
| **Pro** | ~S/ 39 | hasta 25 | Todo lo anterior + grupos ilimitados, ritmos por atleta, plantillas, reportes PDF/Excel, importación con IA |
| **Equipo** | ~S/ 89 | hasta 75 | Pro + 2 coaches, **marca propia** (logo y colores en reportes y link de registro), bandeja de atención |
| **Club** | ~S/ 179 | hasta 200 | Equipo + coaches ilimitados, salidas recurrentes, eventos con inscripción, dashboard del club |

- **Pago anual:** 2 meses gratis (paga 10, usa 12).
- **Prueba:** 30 días del plan Equipo al registrarse como coach, sin tarjeta.
- **Si se pasa del tramo:** aviso amable y 14 días para subir de plan; nunca se
  bloquea a los atletas de golpe.
- **Precio de lanzamiento** para los primeros 20 coaches ("coaches
  fundadores"): 50 % de descuento de por vida mientras sigan suscritos. Así
  se consiguen casos de éxito y testimonios.

**Cómo se eligió el precio:** si un coach en Lima cobra unos S/ 100–200 al
mes por alumno (supuesto a confirmar en las entrevistas), el plan Pro le
cuesta menos que **un solo alumno**. La decisión de pagar tiene que ser
obvia.

### 5.3 Comisión por cobros (fase posterior)

Cuando exista la pasarela (Culqi / Mercado Pago / Stripe, por decidir):

- El coach cobra la mensualidad a sus alumnos **dentro de la app** y ve quién
  pagó y quién no.
- Comisión de la plataforma: **2–3 %** además de la comisión de la pasarela.
- Eventos con inscripción pagada: comisión pequeña por inscripción (o fija
  por evento para clubes en plan Club).

### 5.4 Ingresos opcionales de corredores (sin romper el "gratis")

- **Diseños premium**: plantillas especiales de tarjetas y posters (se pueden
  comprar con pasos del monedero o con un pago pequeño). Todo lo esencial
  sigue gratis.
- **Pósters impresos** de una carrera o de un año completo (alianza con una
  imprenta local; se cobra por pedido).
- **Marketplace de planes de coaches**: un coach vende un plan de 12 semanas
  y la plataforma se queda con un porcentaje. Ver
  `IMPLEMENTACIONES_FUTURAS.md`.

## 6. Costos

| Concepto | Hoy | Al crecer |
|---|---|---|
| Backend (Render) | Plan gratis (se duerme, arranque en frío) | Plan pago obligatorio antes de cobrar a coaches |
| Base de datos (MongoDB Atlas) | Plan gratis | Plan pago al superar el límite de almacenamiento |
| Web (GitHub Pages) | Gratis | Gratis (o dominio propio, ~US$ 10–15/año) |
| IA (chat del coach) | Gemini con cuota gratis; **sin IA funciona igual** con la base propia | Limitar consultas por usuario o reservar la IA para planes de coach |
| Importación con IA | **S/ 0**: el usuario usa su propia IA (ChatGPT, Claude, Gemini) y pega el resultado | S/ 0 |
| Correos (confirmaciones) | SMTP configurable | Proveedor transaccional según volumen |
| Mapas / satélite / relieve | Fuentes abiertas (OSM, Esri, Open-Meteo) | Revisar términos de uso a escala; posible proveedor de pago |
| Tienda de apps | Google Play: pago único | Apple: suscripción anual de desarrollador si se publica en iOS |

**Margen esperado:** el costo de servidor por atleta es muy bajo. Casi todo
el ingreso de un plan es margen, siempre que el backend pase a un plan de
pago estable (un coach que paga no puede esperar el arranque en frío).

## 7. Números de referencia (ejemplo, a validar)

Supuestos: 60 % de coaches en Pro, 30 % en Equipo, 10 % en Club (sin
descuentos).

| Coaches pagando | Ingreso mensual aprox. | Atletas aprox. (gratis) |
|---|---|---|
| 10 | ~S/ 680 | ~250 |
| 50 | ~S/ 3 400 | ~1 300 |
| 150 | ~S/ 10 200 | ~4 000 |

Cálculo por coach promedio: 0,6 × 39 + 0,3 × 89 + 0,1 × 179 ≈ S/ 68.

## 8. Cómo conseguir usuarios

El motor es un círculo:

```
coach se registra → trae 20–30 alumnos (gratis)
      ↑                         ↓
otro corredor se une  ←  alumnos comparten diseños en redes
(y a veces tiene coach)
```

Canales concretos:

1. **Diseños para compartir con marca discreta** ("hecho con HybridPace"):
   cada historia publicada es publicidad gratis.
2. **Coaches fundadores**: visitar 20 coaches y grupos de Lima (Campo de
   Marte, Malecón de Miraflores, Pentagonito, Costa Verde) y ofrecer el
   precio de fundador.
3. **Eventos y carreras pequeñas**: ofrecer gratis la inscripción con link
   público, el QR y los resultados. Cada inscrito conoce la app.
4. **AulaXpert**: comunidad propia y contenido (cómo usar la IA para armar tu
   rutina, cómo leer tus datos de carrera).
5. **Contenido corto** en Instagram/TikTok con los videos 3D y los posters.
6. **Referidos**: un mes gratis al coach que recomienda a otro coach que
   llega a pagar.

## 9. Métricas

| Métrica | Para qué |
|---|---|
| Coaches pagando y ingreso mensual recurrente | Salud del negocio |
| Conversión prueba → pago | Si el producto convence al coach |
| Bajas mensuales de coaches | Si el coach se queda (meta: < 5 % al mes) |
| Atletas activos por coach | Si el coach realmente usa la app con su grupo |
| Corredores activos por semana | Tamaño de la comunidad |
| Diseños compartidos por semana | Fuerza del diferencial y del canal gratis |
| % de sesiones del plan cumplidas | Si el entrenamiento gratis funciona |

## 10. Validación antes de cobrar

Entrevistar a **3–5 coaches** y **5–10 corredores**. Preguntas clave:

**A coaches**
1. ¿Cuántos alumnos tienes y cuánto les cobras al mes?
2. ¿Qué usas hoy para planificar y hacer seguimiento? ¿Qué es lo que más
   tiempo te quita?
3. ¿Has pagado alguna herramienta? ¿Cuánto y por qué la dejaste?
4. Viendo el panel, ¿qué te haría pagar ya? ¿Qué falta?
5. ¿Cuánto pagarías al mes? (preguntar antes de mostrar los precios)

**A corredores**
1. ¿Qué apps usas para correr y para el gym? ¿Pagas alguna?
2. ¿Qué compartes en redes de tus carreras? ¿Qué te gustaría que se viera
   mejor?
3. ¿Seguirías un plan gratis de la app? ¿Qué necesitas para confiar en él?

**Señal para avanzar:** al menos 3 coaches dispuestos a pagar el precio de
fundador.

## 11. Ideas de negocio a futuro

- **Bienestar corporativo (B2B):** retos de pasos y km entre áreas de una
  empresa, con ligas y ranking. Se cobra por empresa. Las ligas, retos y el
  monedero de pasos ya existen.
- **Marcas deportivas y tiendas:** retos patrocinados y premios (sin
  publicidad invasiva).
- **Organizadores de carreras:** inscripción, dorsales, seguimiento en vivo y
  resultados como servicio por evento.
- **Datos anonimizados** (data lake ya preparado) para estudios de salud y
  deporte, **solo con consentimiento** y cumpliendo la Ley 29733.

## 12. Riesgos y cómo mitigarlos

| Riesgo | Mitigación |
|---|---|
| Strava o Garmin copian algo | No competimos en grabar; nuestro foco es el coach peruano, el precio local y el diseño |
| Pocos coaches pagan | Plan gratis útil + precio de fundador + validar antes de construir más |
| Servidor lento (arranque en frío) | Plan pago de Render antes de cobrar |
| Dependencia de APIs de terceros (Strava, mapas, IA) | Todo funciona sin ellas (GPX, mapas abiertos, coach sin IA) |
| Datos personales y de salud | Consentimiento explícito, política de privacidad, mínimo de datos (Ley 29733) |
| Una sola persona desarrollando | Priorizar por impacto; documentar todo; automatizar despliegues |

## 13. Temas legales y administrativos (consultar con un contador o abogado)

- **RUC y comprobantes electrónicos** (boletas/facturas SUNAT) para cobrar
  suscripciones; la pasarela elegida debe facilitarlo.
- **Términos y condiciones** y **política de privacidad** (Ley 29733 de
  Protección de Datos Personales; registro del banco de datos si aplica).
- **Nombre y marca:** buscar "HybridPace" en Indecopi antes de invertir en
  la marca.
- **Libro de reclamaciones virtual** si se vende a consumidores.

## 14. Hoja de ruta comercial

| Etapa | Qué | Cuándo |
|---|---|---|
| 1. Validar | Entrevistas (sección 10), demo con 3 coaches reales usando el panel gratis | Ahora |
| 2. Diferencial | Diseños para compartir y entrenamiento gratis (ver `IMPLEMENTACIONES_FUTURAS.md`, fases A y B) | Siguientes sprints |
| 3. Web pública | Home con planes y precios, "Soy atleta" / "Soy coach" (S10) | Antes de cobrar |
| 4. Cobro | Pasarela, límites por plan, prueba de 30 días (S11) | Tras validar precios |
| 5. Lanzamiento | Dominio, coaches fundadores, contenido en redes (S12) | — |

## 15. Decisiones pendientes (de Jessica)

- [ ] Nombre definitivo (propuesta: **HybridPace** para corredores y
      **HybridPace Coach** para el panel).
- [ ] Precios finales y cortes de atletas por plan (tras las entrevistas).
- [ ] Pasarela de pagos: Culqi, Mercado Pago o Stripe.
- [ ] Persona jurídica para facturar (¿Xpert Impact?).
- [ ] Si la comisión por cobros entra en el primer lanzamiento o después.
