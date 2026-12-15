const express = require('express');
const router = express.Router();
const jwt = require('jsonwebtoken');
const mongoose = require('mongoose');
const auth = require('../middleware/auth');
const TrackingSession = require('../models/TrackingSession');
const LiveMessage = require('../models/LiveMessage');
const User = require('../models/User');
const TrackingLocation = require('../models/TrackingLocation');
const { finalizeSession } = require('../utils/finalizeTracking');
const { clearRoomSession, setSessionIdForRoom } = require('../utils/roomSessions');
const { getCheersRecap, getCheerCountsByRoom } = require('../utils/powerUps');
const { normalizePlannedRoute, samplePoints } = require('../utils/plannedRoute');
const { normalizeBatch, shouldReopenSession, ingestLocationBatch } = require('../utils/locationIngest');
const { linkRegistration } = require('../services/eventLive');
const {
  TRASH_DAYS, purgeDateFor, daysLeft, purgeCutoff, hardDeleteSessions, purgeExpiredTrash,
} = require('../utils/trackingTrash');

// Generar código de sala único (6 caracteres)
function generateRoomCode() {
  return Math.random().toString(36).substring(2, 8).toUpperCase();
}

// Crear nueva sesión de tracking en vivo.
// Con `eventRegistration: {code, doc}` es la carrera de un evento con
// seguimiento en vivo: sale en /e/:slug/vivo y el tiempo se calcula por GPS.
router.post('/create', auth, async (req, res) => {
  try {
    const { title, isPublic, shoeId } = req.body;
    const sport = ['run', 'trail', 'ride'].includes(req.body.sport) ? req.body.sport : 'run';
    let eventLink = null;
    if (req.body.eventRegistration) {
      try {
        eventLink = await linkRegistration(req.user._id, req.body.eventRegistration);
      } catch (e) {
        return res.status(e.status || 500).json({ error: e.message });
      }
    }
    let code = generateRoomCode();

    // Validar que el código no exista
    let existing = await TrackingSession.findOne({ code }).lean();
    while (existing) {
      code = generateRoomCode();
      existing = await TrackingSession.findOne({ code }).lean();
    }

    const session = await TrackingSession.create({
      code,
      runner: req.user._id,
      title: eventLink?.title || title || (sport === 'ride' ? 'Salida en bici' : 'Carrera en Vivo'),
      sport: eventLink ? 'run' : sport,
      // La carrera de un evento siempre es pública: el público la sigue en el mapa del evento.
      isPublic: eventLink ? true : isPublic !== false,
      ...(eventLink ? {
        event: eventLink.event._id,
        eventRegistration: eventLink.registration._id,
        plannedRoute: eventLink.plannedRoute,
      } : {}),
      status: 'active',
      startedAt: new Date(),
      // Zapatilla elegida (si no, se usa la activa al cerrar).
      shoe: mongoose.isValidObjectId(shoeId) ? shoeId : null,
    });
    setSessionIdForRoom(session.code, session._id);

    res.status(201).json({
      success: true,
      roomCode: session.code,
      sessionId: session._id,
      ...(eventLink ? {
        event: {
          title: eventLink.event.title,
          slug: eventLink.event.slug,
          bib: eventLink.registration.bib,
          plannedRoute: eventLink.plannedRoute || null,
        },
      } : {}),
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Unirse a una sala como espectador
router.post('/join', async (req, res) => {
  try {
    const { roomCode } = req.body;

    if (!roomCode || roomCode.length !== 6) {
      return res.status(400).json({ error: 'Código de sala inválido' });
    }

    const session = await TrackingSession.findOne({ code: roomCode.toUpperCase() });

    if (!session || session.deletedAt) {
      return res.status(404).json({ error: 'Sala no encontrada' });
    }

    // Una carrera finalizada también se puede abrir: el espectador la ve en
    // modo repetición (recorrido completo, chat, resumen y 3D). `ended` le
    // dice al cliente que no espere puntos en vivo.
    const ended = session.status !== 'active';

    const authHeader = req.headers.authorization;
    if (authHeader) {
      try {
        const token = authHeader.replace('Bearer ', '');
        const decoded = jwt.verify(token, process.env.JWT_SECRET);
        if (!session.isPublic && session.runner.toString() !== decoded.userId.toString()) {
          return res.status(403).json({ error: 'Esta sesión es privada' });
        }
      } catch (e) {
        return res.status(401).json({ error: 'Token inválido' });
      }
    } else if (!session.isPublic) {
      return res.status(403).json({ error: 'Esta sesión es privada' });
    }

    res.json({
      success: true,
      roomCode: session.code,
      isPublic: session.isPublic,
      runnerId: session.runner,
      startTime: session.startedAt,
      status: session.status,
      sport: session.sport || 'run',
      ended,
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Listar sesiones del usuario autenticado (como corredor), más recientes primero.
// IMPORTANTE: debe ir ANTES de GET /:roomCode o 'sessions' se interpreta como roomCode.
router.get('/sessions', auth, async (req, res) => {
  try {
    const limit = Math.min(parseInt(req.query.limit, 10) || 20, 50);

    const [sessions, trashCount] = await Promise.all([
      TrackingSession.find({ runner: req.user._id, deletedAt: null })
        .sort({ startedAt: -1 })
        .limit(limit)
        .select(
          'code title sport status startedAt endedAt totalDistance avgSpeed maxSpeed avgPace pointCount'
        )
        .lean(),
      TrackingSession.countDocuments({
        runner: req.user._id,
        deletedAt: { $ne: null, $gt: purgeCutoff() },
      }),
    ]);

    // Ánimos recibidos por carrera (1 aggregation para todo el listado).
    const cheerCounts = await getCheerCountsByRoom(sessions.map((s) => s.code));
    for (const s of sessions) s.cheersCount = cheerCounts[s.code] || 0;

    res.json({ success: true, sessions, trashCount });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// ---- Papelera (TRASH_DAYS días). Rutas /sessions/trash ANTES de /sessions/:code.

router.get('/sessions/trash', auth, async (req, res) => {
  try {
    await purgeExpiredTrash(req.user._id);
    const sessions = await TrackingSession.find({ runner: req.user._id, deletedAt: { $ne: null } })
      .sort({ deletedAt: -1 })
      .limit(100)
      .select('code title status startedAt endedAt totalDistance avgPace deletedAt')
      .lean();
    const now = new Date();
    for (const s of sessions) {
      s.purgeAt = purgeDateFor(s.deletedAt);
      s.daysLeft = daysLeft(s.deletedAt, now);
    }
    res.json({ success: true, trashDays: TRASH_DAYS, sessions });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Vaciar papelera (borrado definitivo de todo lo eliminado).
router.delete('/sessions/trash', auth, async (req, res) => {
  try {
    const deleted = await hardDeleteSessions({ runner: req.user._id });
    res.json({ success: true, deleted });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Mover a la papelera. Una carrera en curso no se puede eliminar.
router.delete('/sessions/:code', auth, async (req, res) => {
  try {
    const session = await TrackingSession.findOne({
      code: req.params.code.toUpperCase(),
      runner: req.user._id,
    });
    if (!session) return res.status(404).json({ error: 'Carrera no encontrada' });
    if (session.status === 'active') {
      return res.status(409).json({ error: 'Termina la carrera antes de eliminarla' });
    }
    if (!session.deletedAt) {
      session.deletedAt = new Date();
      await session.save();
    }
    clearRoomSession(session.code);
    res.json({
      success: true,
      deletedAt: session.deletedAt,
      purgeAt: purgeDateFor(session.deletedAt),
      trashDays: TRASH_DAYS,
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Restaurar desde la papelera.
router.post('/sessions/:code/restore', auth, async (req, res) => {
  try {
    const session = await TrackingSession.findOneAndUpdate(
      { code: req.params.code.toUpperCase(), runner: req.user._id, deletedAt: { $ne: null } },
      { $set: { deletedAt: null } },
      { new: true }
    ).lean();
    if (!session) return res.status(404).json({ error: 'No está en la papelera' });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Borrado definitivo de una carrera que ya está en la papelera.
router.delete('/sessions/:code/permanent', auth, async (req, res) => {
  try {
    const deleted = await hardDeleteSessions({
      code: req.params.code.toUpperCase(),
      runner: req.user._id,
    });
    if (!deleted) return res.status(404).json({ error: 'No está en la papelera' });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Obtener información de la sesión actual
router.get('/:roomCode', async (req, res) => {
  try {
    const { roomCode } = req.params;

    const session = await TrackingSession.findOne({ code: roomCode.toUpperCase() }).select(
      '-__v'
    );

    // Eliminada (papelera): para espectadores ya no existe.
    if (!session || session.deletedAt) {
      return res.status(404).json({ error: 'Sala no encontrada' });
    }

    const authHeader = req.headers.authorization;
    if (authHeader) {
      try {
        const token = authHeader.replace('Bearer ', '');
        jwt.verify(token, process.env.JWT_SECRET);
      } catch (e) {
        return res.status(401).json({ error: 'Token inválido' });
      }
    } else if (!session.isPublic) {
      return res.status(403).json({ error: 'Esta sesión es privada' });
    }

    const runnersInfo = await User.findById(session.runner).select('displayName avatar');

    res.json({
      success: true,
      session: {
        code: session.code,
        title: session.title,
        sport: session.sport || 'run',
        status: session.status,
        startedAt: session.startedAt,
        endedAt: session.endedAt || null,
        runner: runnersInfo,
        isPublic: session.isPublic,
        totalDistance: session.totalDistance,
        avgSpeed: session.avgSpeed,
        maxSpeed: session.maxSpeed,
        avgPace: session.avgPace,
        pointCount: session.pointCount,
        plannedRoute: session.plannedRoute && session.plannedRoute.points?.length >= 2
          ? session.plannedRoute
          : null,
      },
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Ruta planificada (.gpx) del corredor: la ven los espectadores con el
// progreso y lo que falta. Body: { name, points: [[lat, lng, ele?], ...] }.
router.post('/:roomCode/route', auth, async (req, res) => {
  try {
    const session = await TrackingSession.findOne({ code: req.params.roomCode.toUpperCase() });
    if (!session) return res.status(404).json({ error: 'Sala no encontrada' });
    if (session.runner.toString() !== req.user._id.toString()) {
      return res.status(403).json({ error: 'Solo el corredor puede subir la ruta' });
    }
    const { route, error } = normalizePlannedRoute(req.body);
    if (error) return res.status(400).json({ error });

    session.plannedRoute = route;
    await session.save();

    const io = req.app.get('io');
    if (io) io.to(session.code).emit('routeUpdated', { route });
    res.json({ success: true, route: { name: route.name, totalDistance: route.totalDistance, elevationGain: route.elevationGain, pointCount: route.points.length } });
  } catch (error) {
    res.status(500).json({ error: 'Error al guardar la ruta' });
  }
});

router.delete('/:roomCode/route', auth, async (req, res) => {
  try {
    const session = await TrackingSession.findOne({ code: req.params.roomCode.toUpperCase() });
    if (!session) return res.status(404).json({ error: 'Sala no encontrada' });
    if (session.runner.toString() !== req.user._id.toString()) {
      return res.status(403).json({ error: 'Solo el corredor puede quitar la ruta' });
    }
    session.plannedRoute = undefined;
    await session.save();
    const io = req.app.get('io');
    if (io) io.to(session.code).emit('routeUpdated', { route: null });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: 'Error al quitar la ruta' });
  }
});

// Terminar sesión
// Lote de puntos GPS del corredor. Es la vía principal de la app: cada
// subida es una petición corta e idempotente que se reintenta sola, mucho
// más estable con datos móviles que mantener un socket abierto.
router.post('/:roomCode/locations', auth, async (req, res) => {
  try {
    const roomCode = req.params.roomCode.toUpperCase();
    const session = await TrackingSession.findOne({ code: roomCode });
    if (!session) {
      return res.status(404).json({ error: 'Sala no encontrada' });
    }
    if (session.runner.toString() !== req.user._id.toString()) {
      return res.status(403).json({ error: 'Solo el corredor puede enviar ubicaciones' });
    }

    const points = normalizeBatch(req.body?.points);
    if (points.length === 0) return res.json({ ok: true, count: 0 });

    const io = req.app.get('io');
    const emit = (event, payload) => { if (io) io.to(roomCode).emit(event, payload); };

    // Sala cerrada por desconexión larga y el corredor sigue corriendo:
    // se reabre (igual que al reconectar el socket).
    if (shouldReopenSession(session, points)) {
      session.status = 'active';
      session.autoClosed = false;
      session.endedAt = undefined;
      await session.save();
      setSessionIdForRoom(session.code, session._id);
      emit('trackingResumed', { message: 'El corredor recuperó la conexión' });
    }

    const count = await ingestLocationBatch({
      roomCode,
      runnerId: req.user._id,
      points,
      TrackingSession,
      TrackingLocation,
      emit,
    });

    const touchRunner = req.app.get('touchRunner');
    if (session.status === 'active' && typeof touchRunner === 'function') {
      touchRunner(roomCode, req.user._id);
    }

    res.json({ ok: true, count });
  } catch (error) {
    console.error('Error guardando lote de ubicaciones:', error);
    res.status(500).json({ error: 'Error guardando ubicaciones' });
  }
});

router.post('/:roomCode/close', auth, async (req, res) => {
  try {
    const { roomCode } = req.params;

    const session = await TrackingSession.findOne({ code: roomCode.toUpperCase() });

    if (!session) {
      return res.status(404).json({ error: 'Sala no encontrada' });
    }

    if (session.runner.toString() !== req.user._id.toString()) {
      return res.status(403).json({ error: 'No tienes permiso para cerrar esta sesión' });
    }

    const clientDistanceKm = Number(req.body?.totalDistance);
    await finalizeSession(session, { clientDistanceKm });
    clearRoomSession(session.code);

    // Recap de ánimos para el resumen del corredor (best-effort: un fallo
    // aquí no debe impedir cerrar la sesión).
    let cheers = null;
    try {
      cheers = await getCheersRecap(session.code);
    } catch (e) {
      console.error('Error calculando recap de ánimos:', e);
    }

    // Notificar a los espectadores en tiempo real que la carrera terminó.
    const io = req.app.get('io');
    if (io) {
      io.to(session.code).emit('trackingStopped', {
        message: 'El corredor ha detenido el tracking',
        totalDistance: session.totalDistance,
        avgSpeed: session.avgSpeed,
        maxSpeed: session.maxSpeed,
        avgPace: session.avgPace,
        pointCount: session.pointCount,
      });
    }

    res.json({
      success: true,
      message: 'Sesión finalizada',
      session: {
        code: session.code,
        totalDistance: session.totalDistance,
        avgSpeed: session.avgSpeed,
        maxSpeed: session.maxSpeed,
        avgPace: session.avgPace,
        pointCount: session.pointCount,
        totalTime: (session.endedAt - session.startedAt) / 1000,
        status: session.status,
      },
      cheers,
      // Récords personales, segmentos, zapatilla y plan (runPostProcess).
      ...(session.$locals.postProcess || { newRecords: [], segments: [], shoe: null, plan: null, event: null }),
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Obtener historial de ubicaciones
// ?limit=N  -> tope de puntos (máx 5000)
// ?recent=true -> devuelve los N puntos MÁS RECIENTES (orden cronológico),
//                 en vez de los N primeros. Lo usa el espectador que se une
//                 tarde a una carrera larga (si no, solo vería el tramo inicial).
router.get('/:roomCode/history', async (req, res) => {
  try {
    const { roomCode } = req.params;
    const limit = Math.min(parseInt(req.query.limit, 10) || 500, 5000);
    const recent = req.query.recent === 'true';
    const full = req.query.full === 'true';
    const code = roomCode.toUpperCase();

    const session = await TrackingSession.findOne({ code }).select('isPublic status deletedAt');
    if (!session || session.deletedAt) {
      return res.status(404).json({ error: 'Sala no encontrada' });
    }
    const authHeader = req.headers.authorization;
    if (!authHeader && !session.isPublic) {
      return res.status(403).json({ error: 'Esta sesión es privada' });
    }
    if (authHeader) {
      try {
        jwt.verify(authHeader.replace('Bearer ', ''), process.env.JWT_SECRET);
      } catch (e) {
        return res.status(401).json({ error: 'Token inválido' });
      }
    }

    let locations;
    if (full) {
      // Todo el recorrido muestreado a ≤ limit puntos (carreras largas).
      // altitude: perfil de elevación en el detalle de carrera.
      const all = await TrackingLocation.find({ roomCode: code })
        .sort({ timestamp: 1 })
        .select('latitude longitude distance speed pace altitude accuracy timestamp -_id')
        .lean();
      locations = samplePoints(all, limit);
    } else if (recent) {
      // Los más recientes primero, y luego se devuelven en orden cronológico
      const latest = await TrackingLocation.find({ roomCode: code })
        .sort({ timestamp: -1 })
        .limit(limit)
        .lean();
      locations = latest.reverse();
    } else {
      locations = await TrackingLocation.find({ roomCode: code })
        .sort({ timestamp: 1 })
        .limit(limit)
        .lean();
    }

    res.json({
      success: true,
      locations,
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Recap de ánimos (power-ups) de una sala: conteo por tipo, top supporters y
// ejemplos de ánimos de voz. Mismas reglas de privacidad que /messages.
router.get('/:roomCode/cheers', async (req, res) => {
  try {
    const code = req.params.roomCode.toUpperCase();
    const session = await TrackingSession.findOne({ code }).select('isPublic');
    if (!session) {
      return res.status(404).json({ error: 'Sala no encontrada' });
    }
    const authHeader = req.headers.authorization;
    if (!authHeader && !session.isPublic) {
      return res.status(403).json({ error: 'Esta sesión es privada' });
    }
    if (authHeader) {
      try {
        jwt.verify(authHeader.replace('Bearer ', ''), process.env.JWT_SECRET);
      } catch (e) {
        return res.status(401).json({ error: 'Token inválido' });
      }
    }

    res.json({ success: true, cheers: await getCheersRecap(code) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// Obtener historial de mensajes
router.get('/:roomCode/messages', async (req, res) => {
  try {
    const { roomCode } = req.params;
    const { limit = 100 } = req.query;

    const session = await TrackingSession.findOne({ code: roomCode.toUpperCase() }).select('isPublic');
    if (!session) {
      return res.status(404).json({ error: 'Sala no encontrada' });
    }
    const authHeader = req.headers.authorization;
    if (!authHeader && !session.isPublic) {
      return res.status(403).json({ error: 'Esta sesión es privada' });
    }
    if (authHeader) {
      try {
        jwt.verify(authHeader.replace('Bearer ', ''), process.env.JWT_SECRET);
      } catch (e) {
        return res.status(401).json({ error: 'Token inválido' });
      }
    }

    const messages = await LiveMessage.find({ roomCode: roomCode.toUpperCase() })
      .sort({ timestamp: -1 })
      .limit(parseInt(limit))
      .populate('sender', 'displayName avatar')
      .lean();

    res.json({
      success: true,
      messages: messages.reverse(),
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;