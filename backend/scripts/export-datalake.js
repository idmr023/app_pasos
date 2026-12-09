#!/usr/bin/env node
/**
 * Export anonimizado al data lake (S3 → Glue → Athena).
 *
 *   node scripts/export-datalake.js --since 2026-01-01 [--until 2026-12-31] [--points] [--out ./datalake-export]
 *
 * Variables de entorno:
 *   MONGODB_URI          (obligatoria)
 *   DATALAKE_SALT        (obligatoria, ≥ 16 caracteres, secreta y FIJA entre exports)
 *   DATALAKE_S3_BUCKET   (opcional: si está, sube a S3; si no, escribe en --out)
 *   DATALAKE_S3_PREFIX   (opcional, por defecto "app-pasos")
 *   AWS_REGION / credenciales estándar de AWS (perfil, rol o variables)
 *
 * Tablas (JSONL.gz particionado por dt=YYYY-MM-DD, formato Hive):
 *   runs, run_points (con --points), daily_steps
 * Ver docs/DATA_LAKE.md para el DDL de Glue/Athena.
 */
require('dotenv').config();
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const mongoose = require('mongoose');
const TrackingSession = require('../models/TrackingSession');
const TrackingLocation = require('../models/TrackingLocation');
const StepEntry = require('../models/StepEntry');
const { getCheerCountsByRoom } = require('../utils/powerUps');
const { runRow, pointRows, partitionKey, hashId, localParts } = require('../utils/anonymize');

function parseArgs(argv) {
  const out = { points: false, out: './datalake-export', tz: -300 };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--points') out.points = true;
    else if (a === '--since') out.since = argv[++i];
    else if (a === '--until') out.until = argv[++i];
    else if (a === '--out') out.out = argv[++i];
    else if (a === '--tz') out.tz = parseInt(argv[++i], 10);
  }
  return out;
}

function groupBy(rows, key) {
  const m = new Map();
  for (const r of rows) {
    const k = r[key];
    if (!m.has(k)) m.set(k, []);
    m.get(k).push(r);
  }
  return m;
}

async function makeWriter() {
  const bucket = process.env.DATALAKE_S3_BUCKET;
  if (bucket) {
    // eslint-disable-next-line global-require
    const { S3Client, PutObjectCommand } = require('@aws-sdk/client-s3');
    const s3 = new S3Client({});
    return {
      where: `s3://${bucket}`,
      async write(key, body) {
        await s3.send(new PutObjectCommand({ Bucket: bucket, Key: key, Body: body, ContentType: 'application/json', ContentEncoding: 'gzip' }));
      },
    };
  }
  return {
    where: null,
    async write(key, body, outDir) {
      const file = path.join(outDir, key);
      fs.mkdirSync(path.dirname(file), { recursive: true });
      fs.writeFileSync(file, body);
    },
  };
}

async function main() {
  const args = parseArgs(process.argv);
  const salt = process.env.DATALAKE_SALT;
  hashId('check', salt); // valida la sal antes de leer nada
  if (!args.since) throw new Error('Falta --since YYYY-MM-DD');
  const since = new Date(`${args.since}T00:00:00Z`);
  const until = args.until ? new Date(`${args.until}T23:59:59Z`) : new Date();
  const prefix = process.env.DATALAKE_S3_PREFIX ?? 'app-pasos';

  await mongoose.connect(process.env.MONGODB_URI);
  const writer = await makeWriter();
  const opts = { salt, tzOffsetMin: args.tz };

  const sessions = await TrackingSession.find({ status: 'completed', deletedAt: null, startedAt: { $gte: since, $lte: until }, totalDistance: { $gt: 0.05 } })
    .select('code runner startedAt endedAt totalDistance avgPace maxSpeed pointCount autoClosed').lean();

  const cheerCounts = await getCheerCountsByRoom(sessions.map((s) => s.code));
  for (const s of sessions) s.cheersCount = cheerCounts[s.code] || 0;

  const runs = [];
  const points = [];
  for (const s of sessions) {
    const pts = await TrackingLocation.find({ roomCode: s.code }).sort({ timestamp: 1 })
      .select('latitude longitude altitude speed timestamp').lean();
    runs.push(runRow(s, pts, opts));
    if (args.points) {
      const dt = localParts(s.startedAt, args.tz).date;
      for (const p of pointRows(s, pts, opts)) points.push({ ...p, dt });
    }
  }

  const steps = await StepEntry.aggregate([
    { $match: { date: { $gte: since, $lte: until } } },
    { $group: { _id: { user: '$user', day: { $dateToString: { format: '%Y-%m-%d', date: '$date' } } }, steps: { $max: '$steps' } } },
  ]);
  const stepRows = steps.map((r) => ({ user_id: hashId(`user:${r._id.user}`, salt), dt: r._id.day, steps: r.steps }));

  let files = 0;
  for (const [table, rows] of [['runs', runs], ['run_points', points], ['daily_steps', stepRows]]) {
    for (const [dt, part] of groupBy(rows, 'dt')) {
      // dt va en la ruta (partición), no dentro de la fila.
      const body = zlib.gzipSync(part.map(({ dt: _dt, ...r }) => JSON.stringify(r)).join('\n') + '\n');
      await writer.write(partitionKey(prefix, table, dt), body, args.out);
      files++;
    }
  }
  console.log(`Export listo: ${runs.length} carreras, ${points.length} puntos, ${stepRows.length} días de pasos → ${files} archivos en ${writer.where || path.resolve(args.out)}`);
  console.log('Recuerda: MSCK REPAIR TABLE (o crawler de Glue) para registrar particiones nuevas.');
  await mongoose.disconnect();
}

if (require.main === module) {
  main().catch((e) => {
    console.error('Error en export:', e.message);
    process.exit(1);
  });
}

module.exports = { parseArgs };
