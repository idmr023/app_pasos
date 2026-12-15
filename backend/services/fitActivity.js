// Actividad desde un archivo .fit (el formato nativo de Garmin, Coros, Suunto,
// Wahoo, Polar…) o del .zip que baja Garmin Connect con "Exportar original".
// Lector propio del protocolo FIT (solo lo que hace falta: file_id, session y
// record); el cálculo de la sesión es el mismo del .gpx (pointsToSession).
// Funciones puras. Ver docs/TRAINING.md.

const zlib = require('zlib');
const { pointsToSession } = require('./gpxActivity');

const FIT_EPOCH_MS = 631065600000; // 1989-12-31T00:00:00Z
const SEMI_TO_DEG = 180 / 2 ** 31;
const MAX_POINTS = 200000; // ~55 h a 1 punto/s

// Tipos base FIT (los 5 bits bajos): [bytes, lector, valor inválido].
const BASE = {
  0x00: [1, 'u8', 0xff], 0x01: [1, 'i8', 0x7f], 0x02: [1, 'u8', 0xff],
  0x03: [2, 'i16', 0x7fff], 0x04: [2, 'u16', 0xffff], 0x05: [4, 'i32', 0x7fffffff],
  0x06: [4, 'u32', 0xffffffff], 0x0a: [1, 'u8', 0], 0x0b: [2, 'u16', 0], 0x0c: [4, 'u32', 0],
  0x0d: [1, 'u8', 0xff],
};

// FIT sport / sub_sport → texto que entiende sportFromType.
const SPORTS = { 1: 'running', 2: 'cycling', 11: 'walking', 17: 'hiking' };
const SUB_TRAIL = 3;
const FILE_COURSE = 6;

class FitError extends Error {}

function readValue(buf, pos, kind, littleEndian) {
  switch (kind) {
    case 'u8': return buf.readUInt8(pos);
    case 'i8': return buf.readInt8(pos);
    case 'u16': return littleEndian ? buf.readUInt16LE(pos) : buf.readUInt16BE(pos);
    case 'i16': return littleEndian ? buf.readInt16LE(pos) : buf.readInt16BE(pos);
    case 'u32': return littleEndian ? buf.readUInt32LE(pos) : buf.readUInt32BE(pos);
    case 'i32': return littleEndian ? buf.readInt32LE(pos) : buf.readInt32BE(pos);
    default: return null;
  }
}

/** Saca el primer .fit de un .zip (Garmin Connect → Exportar original). */
function unzipFit(buf) {
  let eocd = -1;
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 65557); i--) {
    if (buf.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
  }
  if (eocd < 0) throw new FitError('El .zip está dañado.');
  const count = buf.readUInt16LE(eocd + 10);
  let p = buf.readUInt32LE(eocd + 16);
  for (let n = 0; n < count && p + 46 <= buf.length; n++) {
    if (buf.readUInt32LE(p) !== 0x02014b50) break;
    const method = buf.readUInt16LE(p + 10);
    const compSize = buf.readUInt32LE(p + 20);
    const nameLen = buf.readUInt16LE(p + 28);
    const extraLen = buf.readUInt16LE(p + 30);
    const commentLen = buf.readUInt16LE(p + 32);
    const local = buf.readUInt32LE(p + 42);
    const name = buf.toString('utf8', p + 46, p + 46 + nameLen);
    p += 46 + nameLen + extraLen + commentLen;
    if (!/\.fit$/i.test(name)) continue;
    const start = local + 30 + buf.readUInt16LE(local + 26) + buf.readUInt16LE(local + 28);
    const data = buf.subarray(start, start + compSize);
    if (method === 0) return data;
    if (method === 8) return zlib.inflateRawSync(data, { maxOutputLength: 64 * 1024 * 1024 });
    throw new FitError('El .zip usa una compresión que no se puede leer.');
  }
  throw new FitError('El .zip no trae ningún archivo .fit.');
}

/**
 * Lee los puntos de un .fit. → {name, type, fileType, points[{lat, lon, ele, t, hr, cad, dist}]}
 * Lanza FitError si el archivo no es FIT o está cortado antes de los datos.
 */
function parseFitPoints(input) {
  let buf = Buffer.isBuffer(input) ? input : Buffer.from(input || []);
  if (buf.length >= 4 && buf.readUInt32LE(0) === 0x04034b50) buf = unzipFit(buf);
  if (buf.length < 12 || buf.toString('ascii', 8, 12) !== '.FIT') throw new FitError('No es un archivo .fit válido.');

  const defs = new Map(); // tipo local → definición
  const points = [];
  let sport = null;
  let subSport = null;
  let fileType = null;
  let lastTs = null;
  let pos = 0;

  // Puede haber varios FIT encadenados: se leen todos.
  while (pos + 12 <= buf.length && buf.toString('ascii', pos + 8, pos + 12) === '.FIT') {
    const headerSize = buf.readUInt8(pos);
    const dataSize = buf.readUInt32LE(pos + 4);
    let p = pos + headerSize;
    const end = Math.min(buf.length, p + dataSize);
    defs.clear();

    while (p < end) {
      const h = buf.readUInt8(p++);
      let local;
      let tsOffset = null;
      if (h & 0x80) { // cabecera de hora comprimida
        local = (h >> 5) & 0x03;
        tsOffset = h & 0x1f;
      } else if (h & 0x40) { // definición
        if (p + 5 > end) break;
        const littleEndian = buf.readUInt8(p + 1) === 0;
        const global = littleEndian ? buf.readUInt16LE(p + 2) : buf.readUInt16BE(p + 2);
        const n = buf.readUInt8(p + 4);
        p += 5;
        const fields = [];
        for (let i = 0; i < n && p + 3 <= end; i++, p += 3) {
          fields.push({ num: buf.readUInt8(p), size: buf.readUInt8(p + 1), base: buf.readUInt8(p + 2) & 0x1f });
        }
        let devSize = 0;
        if (h & 0x20) {
          const nd = buf.readUInt8(p++);
          for (let i = 0; i < nd && p + 3 <= end; i++, p += 3) devSize += buf.readUInt8(p + 1);
        }
        defs.set(h & 0x0f, { global, littleEndian, fields, devSize });
        continue;
      } else {
        local = h & 0x0f;
      }

      const def = defs.get(local);
      if (!def) throw new FitError('El .fit está dañado (mensaje sin definición).');
      const msg = {};
      for (const f of def.fields) {
        const spec = BASE[f.base];
        if (spec && spec[0] === f.size && p + f.size <= end) {
          const v = readValue(buf, p, spec[1], def.littleEndian);
          if (v !== spec[2]) msg[f.num] = v;
        }
        p += f.size;
      }
      p += def.devSize;
      if (p > end) break;

      if (msg[253] != null) lastTs = msg[253];
      else if (tsOffset != null && lastTs != null) {
        const low = lastTs % 32; // sin operadores de bits: son uint32
        lastTs = lastTs - low + tsOffset + (tsOffset < low ? 32 : 0);
        msg[253] = lastTs;
      }

      if (def.global === 0) {
        if (msg[0] != null) fileType = msg[0];
      } else if (def.global === 18 || def.global === 12) { // session / sport
        if (msg[5] != null && def.global === 18) sport = msg[5];
        if (msg[0] != null && def.global === 12 && sport == null) sport = msg[0];
        if (msg[6] != null && def.global === 18) subSport = msg[6];
        if (msg[1] != null && def.global === 12 && subSport == null) subSport = msg[1];
      } else if (def.global === 20 && msg[253] != null && points.length < MAX_POINTS) { // record
        const lat = msg[0] != null ? msg[0] * SEMI_TO_DEG : null;
        const lon = msg[1] != null ? msg[1] * SEMI_TO_DEG : null;
        const altRaw = msg[78] ?? msg[2];
        const hr = msg[3];
        const cad = msg[4];
        const hasPos = lat != null && lon != null && Math.abs(lat) <= 90 && Math.abs(lon) <= 180;
        points.push({
          lat: hasPos ? lat : null,
          lon: hasPos ? lon : null,
          ele: altRaw != null ? altRaw / 5 - 500 : null,
          t: FIT_EPOCH_MS + msg[253] * 1000,
          hr: hr >= 30 && hr <= 240 ? hr : null,
          cad: cad > 0 && cad < 300 ? cad : null,
          dist: msg[5] != null ? msg[5] / 100 : null,
        });
      }
    }
    pos += headerSize + dataSize + 2; // + CRC del archivo
  }

  let type = SPORTS[sport] || '';
  if (sport === 1 && subSport === SUB_TRAIL) type = 'trail running';
  return { name: '', type, fileType, points };
}

/**
 * Convierte el .fit (o .zip de Garmin) en una sesión de Entrenamiento.
 * → { session, stats, hash } o { error } (mismo formato que gpxToSession).
 */
function fitToSession(input, opts = {}) {
  let parsed;
  try {
    parsed = parseFitPoints(input);
  } catch (err) {
    if (err instanceof FitError) return { error: err.message };
    return { error: 'No se pudo leer el .fit: el archivo está dañado o cortado.' };
  }
  const { type, fileType, points: raw } = parsed;
  if (fileType === FILE_COURSE) return { error: 'Ese .fit es una ruta (curso), no una actividad grabada.' };
  // Sin distancia del reloj en todos los puntos, se usa solo el GPS (como el .gpx).
  const usable = raw.filter((p) => p.lat != null || p.dist != null);
  const allDevice = usable.length > 0 && usable.every((p) => p.dist != null);
  const pts = (allDevice ? usable : usable.filter((p) => p.lat != null).map((p) => ({ ...p, dist: null })))
    .sort((a, b) => a.t - b.t);
  if (pts.length < 2) return { error: 'El .fit no tiene recorrido: ¿es una actividad de fuerza o de gimnasio?' };
  return pointsToSession({ name: '', type, pts }, opts);
}

module.exports = { fitToSession, parseFitPoints };
