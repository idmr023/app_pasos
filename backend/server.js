const express = require('express');
const http = require('http');
const mongoose = require('mongoose');
const cors = require('cors');
const helmet = require('helmet');
const compression = require('compression');
const rateLimit = require('express-rate-limit');
const { ipKeyGenerator } = require('express-rate-limit');
const dns = require('dns');
require('dotenv').config();

const { Server } = require('socket.io');

const authRoutes = require('./routes/auth');
const challengeRoutes = require('./routes/challenges');
const stepRoutes = require('./routes/steps');
const xpRoutes = require('./routes/xp');
const gymRoutes = require('./routes/gym');
const chatRoutes = require('./routes/chat');
const routeRoutes = require('./routes/routes');
const trackingRoutes = require('./routes/tracking');
const gameRoutes = require('./routes/game');
const walletRoutes = require('./routes/wallet');
const leagueRoutes = require('./routes/leagues');
const trainingRoutes = require('./routes/training');
const runRoutes = require('./routes/runs');
const shoeRoutes = require('./routes/shoes');
const segmentRoutes = require('./routes/segments');
const planRoutes = require('./routes/plan');
const clubRoutes = require('./routes/clubs');
const safetyRoutes = require('./routes/safety');
const coachRoutes = require('./routes/coach');

// Modelos para el manejo de sockets
const jwt = require('jsonwebtoken');
const User = require('./models/User');
const TrackingSession = require('./models/TrackingSession');
const TrackingLocation = require('./models/TrackingLocation');
const LiveMessage = require('./models/LiveMessage');
const { finalizeSession } = require('./utils/finalizeTracking');
const { normalizeLocationPoint } = require('./utils/plannedRoute');
const { normalizeBatch, ingestLocationBatch } = require('./utils/locationIngest');
const { normalizeSpectatorName, NAME_REQUIRED } = require('./utils/spectatorName');
const {
  getSessionIdForRoom,
  clearRoomSession,
  setSessionIdForRoom,
} = require('./utils/roomSessions');

dns.setServers(['8.8.8.8', '1.1.1.1']);

const app = express();
app.set('trust proxy', 1);

const allowedOrigins = (process.env.CORS_ORIGINS || '')
  .split(',')
  .map(o => o.trim())
  .filter(Boolean);

app.use(helmet({
  crossOriginResourcePolicy: { policy: 'cross-origin' },
  contentSecurityPolicy: {
    directives: {
      defaultSrc: ["'self'"],
      // 'wasm-unsafe-eval': la app web de Flutter (public/app) compila CanvasKit (WebAssembly).
      scriptSrc: ["'self'", "'unsafe-inline'", "'wasm-unsafe-eval'", 'https://unpkg.com', 'https://cdn.socket.io'],
      workerSrc: ["'self'", 'blob:'],
      styleSrc: ["'self'", "'unsafe-inline'", 'https://unpkg.com'],
      imgSrc: [
        "'self'",
        'data:',
        'https://*.tile.openstreetmap.org',
        'https://basemaps.cartocdn.com',
        'https://server.arcgisonline.com',
        'https://unpkg.com',
        // Vista 3D de track.html: relieve (AWS Terrain Tiles) + texturas en canvas.
        'https://s3.amazonaws.com',
        'blob:',
      ],
      connectSrc: ["'self'", 'https:', 'wss:', 'ws:'],
      fontSrc: ["'self'", 'https://unpkg.com', 'https://fonts.gstatic.com', 'data:'],
    },
  },
}));
app.use(cors(allowedOrigins.length > 0
  ? { origin: allowedOrigins }
  : {}
));
// gzip: el catálogo de ejercicios, historiales y rutas pesan 3–10 veces
// menos. La app (dart:io) descomprime sola. No afecta a Socket.IO.
app.use(compression({ threshold: 1024 }));
// .gpx de una actividad larga (maratón a 1 punto/s ≈ 6–10 MB) o .fit en base64: límite propio.
app.use('/api/training/sessions/gpx', express.json({ limit: '15mb' }));
// Comprobante de pago en base64 (≤ 1,5 MB de imagen ≈ 2 MB de texto).
app.use('/api/public/registrations', express.json({ limit: '3mb' }));
app.use(express.json({ limit: '2mb' }));

const apiLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 300,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Demasiadas peticiones, intenta de nuevo en unos minutos' },
  // El corredor sube su GPS cada pocos segundos: tiene su propio límite
  // abajo (con datos móviles muchos usuarios comparten IP por CGNAT).
  skip: (req) => LOCATIONS_PATH.test(req.path),
});

const LOCATIONS_PATH = /^\/tracking\/[^/]+\/locations\/?$/;
const locationsLimiter = rateLimit({
  windowMs: 60 * 1000,
  max: 120,
  standardHeaders: true,
  legacyHeaders: false,
  // Por usuario (token), no por IP.
  keyGenerator: (req) => req.header('Authorization') || ipKeyGenerator(req.ip),
  message: { error: 'Demasiadas subidas de ubicación' },
});

app.use('/api', apiLimiter);
app.use('/api/tracking/:roomCode/locations', locationsLimiter);

const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 10,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Demasiados intentos, intenta de nuevo en 15 minutos' },
});

app.use('/api/auth/login', authLimiter);
app.use('/api/auth/register', authLimiter);
app.use('/api/auth/verify-security', authLimiter);
app.use('/api/auth/delete-account', authLimiter);

const chatLimiter = rateLimit({
  windowMs: 60 * 1000,
  max: 20,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Estás enviando mensajes muy rápido' },
});

app.use('/api/chat', chatLimiter);

mongoose.connect(process.env.MONGODB_URI, {
  serverSelectionTimeoutMS: 5000,
  socketTimeoutMS: 45000,
  maxPoolSize: 50,
})
  .then(() => {
    console.log('Conectado a MongoDB Atlas');
    // Papelera de recorridos: borra lo que lleva > 15 días eliminado. También
    // se purga al abrir la papelera (Render dormido no corre el intervalo).
    const { purgeExpiredTrash } = require('./utils/trackingTrash');
    const purge = () => purgeExpiredTrash()
      .then((n) => { if (n) console.log(`[Tracking] Papelera: ${n} carrera(s) purgadas`); })
      .catch((e) => console.error('[Tracking] Error purgando papelera:', e.message));
    purge();
    setInterval(purge, 6 * 60 * 60 * 1000).unref();
    // Social runs cerca de ti: copia local del catálogo externo (cada 12 h).
    const { syncSocialRuns } = require('./services/socialRunsSync');
    syncSocialRuns();
    setInterval(syncSocialRuns, 60 * 60 * 1000).unref();
  })
  .catch(err => console.error('Error conectando a MongoDB:', err));

app.use('/api/auth', authRoutes);
app.use('/api/challenges', challengeRoutes);
app.use('/api/steps', stepRoutes);
app.use('/api/xp', xpRoutes);
app.use('/api/gym', gymRoutes);
app.use('/api/chat', chatRoutes);
app.use('/api/routes', routeRoutes);
app.use('/api/tracking', trackingRoutes);
app.use('/api/game', gameRoutes);
app.use('/api/wallet', walletRoutes);
app.use('/api/leagues', leagueRoutes);
app.use('/api/training', trainingRoutes);
app.use('/api/runs', runRoutes);
app.use('/api/shoes', shoeRoutes);
app.use('/api/segments', segmentRoutes);
app.use('/api/plan', planRoutes);
app.use('/api/clubs', clubRoutes);
app.use('/api/safety', safetyRoutes);
app.use('/api/coach', coachRoutes);
app.use('/api/body', require('./routes/body'));
app.use('/api/nutrition', require('./routes/nutrition'));
app.use('/api/run-workouts', require('./routes/runWorkouts'));
app.use('/api/import', require('./routes/importBundle'));
app.use('/api/social-runs', require('./routes/socialRuns'));
// Inscripción pública a eventos de clubes (sin cuenta). Ver docs/PANEL.md.
app.use('/api/public', require('./routes/publicEvents'));

// Visor público de seguimiento en vivo (enlace compartible)
const path = require('path');
// Librerías del visor servidas desde aquí (sin CDN): mp4-muxer para el video.
app.use('/vendor', express.static(path.join(__dirname, 'public', 'vendor'), { maxAge: '7d' }));
app.get('/track/:code', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'track.html'));
});

// Página pública de un evento: inscripción, pago y estado (sin app).
app.get(['/e/:slug', '/e/:slug/r/:code'], (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'event.html'));
});
// Evento en vivo: todos los corredores en un mapa, búsqueda por dorsal y ánimos.
app.get('/e/:slug/vivo', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'event-live.html'));
});

// Vincula el dominio con la app Android: Google Contraseñas comparte las
// credenciales web ↔ app. Huellas en ANDROID_CERT_SHA256 (utils/assetLinks.js).
const { buildAssetLinks } = require('./utils/assetLinks');
app.get('/.well-known/assetlinks.json', (req, res) => {
  res.setHeader('Cache-Control', 'public, max-age=3600');
  res.json(buildAssetLinks());
});

app.get('/api/health', (req, res) => {
  res.json({ status: 'ok', message: 'HybridPace API funcionando' });
});

// App web (Flutter) en la raíz: https://<backend>/ . Se compila en el deploy
// a public/app (no está en git; ver docs/PANEL.md → "Publicar la versión
// web"). Si no existe, todo sigue como antes (solo API + páginas públicas).
const webDir = path.join(__dirname, 'public', 'app');
if (require('fs').existsSync(path.join(webDir, 'index.html'))) {
  // index.html, el service worker y el bootstrap cambian en cada versión: sin
  // caché. El resto (main.dart.js, canvaskit, assets) se puede cachear 1 h.
  const fresh = /(index\.html|flutter_service_worker\.js|flutter_bootstrap\.js|version\.json|manifest\.json)$/;
  app.use(express.static(webDir, {
    index: false,
    maxAge: '1h',
    setHeaders: (res, file) => { if (fresh.test(file)) res.setHeader('Cache-Control', 'no-cache'); },
  }));
  // Cualquier otra ruta GET que no sea de la API ni de las páginas públicas → la app.
  app.get(/^\/(?!api\/|socket\.io\/|e\/|track\/|vendor\/).*/, (req, res) => {
    res.setHeader('Cache-Control', 'no-cache');
    res.sendFile(path.join(webDir, 'index.html'));
  });
}

app.use((req, res) => {
  res.status(404).json({ error: 'Ruta no encontrada' });
});

app.use((err, req, res, next) => {
  console.error('Error global:', err.message);
  if (err.type === 'entity.too.large') {
    return res.status(413).json({ error: 'El payload es demasiado grande' });
  }
  res.status(err.status || 500).json({ error: 'Error interno del servidor' });
});

// --- Configuración de Socket.IO ---
const powerUps = require('./utils/powerUps');
const runnerTimers = {};
// Carreras largas con mala señal (arena, cerros): 20 min de gracia antes de
// cerrar la sala; si el corredor vuelve después, se reabre (autoClosed).
const runnerDisconnectGraceMs = Number(process.env.RUNNER_GRACE_MS) || 20 * 60 * 1000;

const server = http.createServer(app);
const io = new Server(server, {
  cors: {
    origin: allowedOrigins.length > 0 ? allowedOrigins : '*',
    methods: ['GET', 'POST'],
  },
  // Con datos móviles la conexión muere en silencio al cambiar de antena.
  // Antes se tardaba 25 s + 60 s (85 s) en detectarlo y la app quedaba
  // "sin internet" ese tiempo; ahora ~40 s (y el corredor lo detecta antes
  // por el ack de locationBatch).
  pingTimeout: 20000,
  pingInterval: 20000,
});

// Cierre automático de la sala si el corredor desaparece. Se programa al
// caerse su socket y se reprograma con cada lote de puntos que llega por
// HTTP: si el socket murió pero los puntos siguen llegando, la carrera sigue
// viva y la sala no se cierra.
function scheduleRunnerClose(roomCode, userId) {
  const timerKey = `${roomCode}:${userId}`;
  if (runnerTimers[timerKey]) clearTimeout(runnerTimers[timerKey]);
  runnerTimers[timerKey] = setTimeout(async () => {
    delete runnerTimers[timerKey];
    try {
      // Si el 'disconnect' de un socket viejo llegó después de que el
      // corredor ya se reconectó con otro, no cerrar la sala.
      const inRoom = await io.in(roomCode).fetchSockets();
      if (inRoom.some((s) => s.handshake?.query?.isRunner === 'true')) return;
      const session = await TrackingSession.findOne({ code: roomCode });
      if (session && session.status === 'active') {
        await finalizeSession(session, { autoClosed: true });
        clearRoomSession(roomCode);
        io.to(roomCode).emit('trackingStopped', {
          message: 'El corredor perdió la conexión. Si vuelve, la carrera continúa.',
          totalDistance: session.totalDistance,
          avgSpeed: session.avgSpeed,
          maxSpeed: session.maxSpeed,
          avgPace: session.avgPace,
          pointCount: session.pointCount,
        });
      }
    } catch (err) {
      console.error('Error en runner disconnect timeout:', err);
    }
  }, runnerDisconnectGraceMs);
}

/** Llamado por la ruta HTTP de ubicaciones: el corredor sigue activo. */
function touchRunner(roomCode, userId) {
  const timerKey = `${roomCode}:${userId}`;
  if (runnerTimers[timerKey]) scheduleRunnerClose(roomCode, userId);
}
app.set('touchRunner', touchRunner);

// Exponer io a las rutas Express (p.ej. /tracking/:roomCode/close) para
// poder notificar a los espectadores en tiempo real al cerrar una sesión.
app.set('io', io);

// Middleware de autenticación para sockets
io.use(async (socket, next) => {
  const token = socket.handshake.auth?.token;
  const roomCode = socket.handshake.query?.roomCode;
  const isRunner = socket.handshake.query?.isRunner === 'true';

  // Espectador invitado (sin cuenta): permitido solo como espectador y con
  // nombre obligatorio (ver utils/spectatorName.js). El cliente recibe
  // connect_error con message 'NAME_REQUIRED' y debe pedirlo.
  if (!token && !isRunner) {
    const guestName = normalizeSpectatorName(socket.handshake.query?.guestName);
    if (!guestName) return next(new Error(NAME_REQUIRED));
    socket.user = { displayName: guestName, avatar: null, isGuest: true };
    socket.displayName = guestName;
    socket.userId = null;
    socket.roomCode = roomCode?.toUpperCase();
    socket.isRunner = false;
    return next();
  }

  if (!token) {
    return next(new Error('Authentication error: Missing token'));
  }

  try {
    const decoded = jwt.verify(token, process.env.JWT_SECRET);
    const user = await User.findById(decoded.userId).select('-password');
    if (!user) {
      return next(new Error('Authentication error: User not found'));
    }

    socket.user = user;
    socket.userId = user._id;
    socket.roomCode = roomCode?.toUpperCase();
    socket.isRunner = isRunner;
    // El espectador con cuenta elige con qué nombre aparece en el chat (lo
    // pide la app al unirse); si no manda uno válido, el de su perfil.
    socket.displayName = (!isRunner && normalizeSpectatorName(socket.handshake.query?.spectatorName))
      || user.displayName || user.username;

    if (socket.isRunner) {
      const timerKey = `${socket.roomCode}:${socket.userId}`;
      if (runnerTimers[timerKey]) {
        clearTimeout(runnerTimers[timerKey]);
        delete runnerTimers[timerKey];
      }
    }

    next();
  } catch (err) {
    next(new Error('Authentication error: Invalid token'));
  }
});

io.on('connection', (socket) => {
  const userName = socket.displayName || socket.user.displayName || socket.user.username;
  console.log(`User ${userName} connected (ID: ${socket.userId}) to room ${socket.roomCode}`);

  // Validar sala
  if (!socket.roomCode) {
    socket.emit('error', { message: 'Missing room code' });
    socket.disconnect(true);
    return;
  }

  // Unir a la sala
  socket.join(socket.roomCode);

  // Corredor que vuelve tras una desconexión larga: si el timer ya cerró la
  // sala, se reabre para que la carrera continúe para los espectadores.
  if (socket.isRunner && socket.userId) {
    TrackingSession.findOne({ code: socket.roomCode, runner: socket.userId })
      .then(async (session) => {
        if (session && session.status === 'completed' && session.autoClosed) {
          session.status = 'active';
          session.autoClosed = false;
          session.endedAt = undefined;
          await session.save();
          setSessionIdForRoom(session.code, session._id);
          io.to(socket.roomCode).emit('trackingResumed', {
            message: 'El corredor recuperó la conexión',
          });
        }
      })
      .catch((err) => console.error('Error reabriendo sesión:', err));
  }

  // Confirmar conexión
  socket.emit('connected', {
    roomCode: socket.roomCode,
    isRunner: socket.handshake.query?.isRunner === 'true',
    message: 'Conectado a la sala en vivo',
  });

  // Notificar a la sala
  socket.to(socket.roomCode).emit('userJoined', {
    userId: socket.userId,
    name: userName,
    message: `${userName} se unió a la sala`,
  });

  // Evento: Actualización de ubicación (corredor)
  socket.on('locationUpdate', async (data) => {
    if (socket.handshake.query?.isRunner !== 'true') {
      return; // Solo el corredor puede enviar ubicaciones
    }

    const point = normalizeLocationPoint(data);
    if (!point) return;

    try {
      const sessionId = await getSessionIdForRoom(socket.roomCode, TrackingSession);

      // Guardar ubicación en MongoDB
      await TrackingLocation.create({
        ...point,
        roomCode: socket.roomCode,
        session: sessionId,
        runner: socket.userId,
        timestamp: new Date(point.timestamp),
      });

      // Retransmitir a todos los espectadores
      socket.to(socket.roomCode).emit('locationUpdate', point);
    } catch (err) {
      console.error('Error saving location:', err);
      socket.emit('error', { message: 'Error guardando ubicación' });
    }
  });

  // Evento: lote de ubicaciones con ack (corredor). La app encola todos los
  // puntos y los envía así; sin señal se acumulan y llegan al reconectar.
  // Idempotente: un lote reenviado (ack perdido) no duplica puntos.
  // Vía antigua (apps anteriores): la app actual envía por HTTP
  // POST /api/tracking/:roomCode/locations, que usa la misma ingesta.
  socket.on('locationBatch', async (data, ack) => {
    const reply = typeof ack === 'function' ? ack : () => {};
    if (socket.handshake.query?.isRunner !== 'true') {
      return reply({ ok: false, error: 'Solo el corredor' });
    }
    const points = normalizeBatch(data?.points);
    if (points.length === 0) return reply({ ok: true, count: 0 });

    try {
      const count = await ingestLocationBatch({
        roomCode: socket.roomCode,
        runnerId: socket.userId,
        points,
        TrackingSession,
        TrackingLocation,
        emit: (event, payload) => socket.to(socket.roomCode).emit(event, payload),
      });
      reply({ ok: true, count });
    } catch (err) {
      console.error('Error saving location batch:', err);
      reply({ ok: false, error: 'Error guardando ubicaciones' });
    }
  });

  // Evento: Mensaje de chat
  socket.on('chatMessage', async (data) => {
    const { message } = data;

    if (!message || message.trim().length === 0) {
      return socket.emit('error', { message: 'Mensaje vacío' });
    }

    if (message.trim().length > 1000) {
      return socket.emit('error', { message: 'Mensaje demasiado largo' });
    }

    try {
      const session = await TrackingSession.findOne({
        code: socket.roomCode,
      }).select('status');
      if (!session || session.status !== 'active') {
        return socket.emit('error', {
          message: 'El chat está cerrado porque la actividad ya finalizó',
        });
      }

      // Determinar tipo de remitente
      const isRunnerQuery = socket.handshake.query?.isRunner === 'true';
      // Invitados web pueden cambiar su nombre a mitad de la sala (se valida
      // igual que en el handshake); el resto usa el nombre de la conexión.
      const requestedName = normalizeSpectatorName(data?.senderName);
      const senderDisplayName =
        socket.user?.isGuest && requestedName
          ? requestedName
          : userName;

      // Guardar mensaje en MongoDB
      const chatMsg = await LiveMessage.create({
        roomCode: socket.roomCode,
        sender: socket.userId,
        senderName: senderDisplayName,
        senderType: isRunnerQuery ? 'runner' : 'spectator',
        message: message.trim(),
        timestamp: new Date(),
      });

      // Retransmitir a todos en la sala
      io.to(socket.roomCode).emit('chatMessage', {
        message: message.trim(),
        senderId: socket.userId,
        senderName: senderDisplayName,
        senderAvatar: socket.user.avatar,
        timestamp: chatMsg.timestamp.toISOString(),
        senderType: isRunnerQuery ? 'runner' : 'spectator',
      });
    } catch (err) {
      console.error('Error saving chat message:', err);
      socket.emit('error', { message: 'Error enviando mensaje' });
    }
  });

  // Evento: Power-up / ánimo en vivo (espectadores, invitados incluidos).
  // Payload: { type, text?, senderName? }. Ver docs/LIVE_CHEERS.md.
  socket.on('powerUp', async (data) => {
    if (socket.handshake.query?.isRunner === 'true') {
      return socket.emit('error', { message: 'El corredor no puede enviarse ánimos' });
    }
    const type = data?.type;
    if (!powerUps.isValidPowerUpType(type)) {
      return socket.emit('error', { message: 'Tipo de ánimo inválido', code: 'POWERUP_INVALID' });
    }
    const customText = type === 'voz' ? powerUps.sanitizeCustomText(data?.text) : '';
    if (type === 'voz' && !customText) {
      return socket.emit('error', { message: 'Escribe tu ánimo antes de enviarlo', code: 'POWERUP_INVALID' });
    }

    // Rate limit server-side por socket (antes de tocar la DB).
    const retryInMs = powerUps.consumePowerUpSlot(socket);
    if (retryInMs > 0) {
      return socket.emit('error', {
        message: `Espera ${Math.ceil(retryInMs / 1000)} s para mandar otro ánimo`,
        code: 'POWERUP_COOLDOWN',
        retryInMs,
      });
    }

    try {
      const session = await TrackingSession.findOne({ code: socket.roomCode }).select('_id status');
      if (!session || session.status !== 'active') {
        return socket.emit('error', { message: 'La actividad ya finalizó' });
      }

      const requestedName = normalizeSpectatorName(data?.senderName);
      const senderName = socket.user?.isGuest && requestedName ? requestedName : userName;

      const saved = await LiveMessage.create({
        roomCode: socket.roomCode,
        session: session._id,
        sender: socket.userId,
        senderName,
        senderType: 'spectator',
        message: powerUps.buildDisplayMessage(type, senderName, customText),
        kind: 'powerUp',
        powerUpType: type,
        timestamp: new Date(),
      });
      const stats = await powerUps.getLiveCheerStats(socket.roomCode);

      io.to(socket.roomCode).emit('powerUp', {
        type,
        emoji: powerUps.POWER_UP_TYPES[type].emoji,
        message: saved.message,
        speech: powerUps.buildSpeech(type, senderName, customText),
        text: customText || null,
        senderId: socket.userId,
        senderName,
        senderType: 'spectator',
        timestamp: saved.timestamp.toISOString(),
        stats,
      });
    } catch (err) {
      console.error('Error saving power-up:', err);
      socket.emit('error', { message: 'Error enviando ánimo' });
    }
  });

  // Evento: Detener tracking (corredor)
  socket.on('stopTracking', async () => {
    const isRunnerQuery = socket.handshake.query?.isRunner === 'true';
    
    if (!isRunnerQuery) {
      return socket.emit('error', { message: 'Only runner can stop tracking' });
    }

    try {
      const session = await TrackingSession.findOne({ code: socket.roomCode });
      await finalizeSession(session);
      clearRoomSession(socket.roomCode);

      // Notificar a todos con las estadísticas finales
      io.to(socket.roomCode).emit('trackingStopped', {
        message: 'El corredor ha detenido el tracking',
        totalDistance: session ? session.totalDistance : 0,
        avgSpeed: session ? session.avgSpeed : 0,
        maxSpeed: session ? session.maxSpeed : 0,
        avgPace: session ? session.avgPace : 0,
        pointCount: session ? session.pointCount : 0,
      });
    } catch (err) {
      console.error('Error stopping tracking:', err);
      socket.emit('error', { message: 'Error deteniendo tracking' });
    }
  });

  // Evento: Disconnect
  socket.on('disconnect', async () => {
    console.log(`User ${userName} disconnected from room ${socket.roomCode}`);
    socket.to(socket.roomCode).emit('userLeft', {
      userId: socket.userId,
      name: userName,
      message: `${userName} ha dejado la sala`,
    });

    if (socket.isRunner) {
      scheduleRunnerClose(socket.roomCode, socket.userId);
    }
  });
});

const BASE_PORT = Number(process.env.PORT) || 3000;
const MAX_PORT_ATTEMPTS = 10;
let currentPort = BASE_PORT;

// Si el puerto está ocupado (EADDRINUSE), prueba el siguiente (3001, 3002, …).
server.on('error', (err) => {
  if (err.code === 'EADDRINUSE' && currentPort < BASE_PORT + MAX_PORT_ATTEMPTS - 1) {
    console.warn(`Puerto ${currentPort} en uso, probando ${currentPort + 1}...`);
    currentPort += 1;
    server.listen(currentPort);
    return;
  }
  console.error('Error al iniciar el servidor:', err);
  process.exit(1);
});

server.on('listening', () => {
  console.log(`Servidor corriendo en puerto ${currentPort}`);
  if (currentPort !== BASE_PORT) {
    console.warn(`OJO: el puerto ${BASE_PORT} estaba ocupado. Usa BACKEND_URL=http://<tu-ip>:${currentPort}/api en Flutter.`);
  }
});

server.listen(currentPort);
