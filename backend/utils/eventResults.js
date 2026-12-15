// Resultados de un evento (Sprint 6): tiempos por dorsal y clasificación por
// categoría (y por género dentro de la categoría). Funciones puras; las rutas
// (routes/clubEvents.js y routes/publicEvents.js) cargan y guardan.
// Ver docs/PANEL.md.

const STATUSES = ['finished', 'dnf', 'dns', 'dq'];
const STATUS_WORDS = {
  dnf: 'dnf', abandono: 'dnf', abandonó: 'dnf', retirado: 'dnf', 'no terminó': 'dnf',
  dns: 'dns', 'no largó': 'dns', 'no corrió': 'dns', ausente: 'dns',
  dq: 'dq', dsq: 'dq', descalificado: 'dq',
};
const STATUS_LABEL = { finished: 'Llegó', dnf: 'No terminó', dns: 'No largó', dq: 'Descalificado' };
const MAX_SEC = 48 * 3600;

/**
 * "45:12" | "1:02:03" | "0:45:12.4" | "1h02m03s" | "45m12s" → segundos (entero)
 * o null. Con dos partes es mm:ss (una carrera de club rara vez pasa de 99 min
 * sin escribir la hora).
 */
function parseTime(raw) {
  const s = String(raw ?? '').trim().toLowerCase().replace(',', '.');
  if (!s) return null;
  let sec = null;
  let m = /^(\d{1,2}):(\d{1,2}):(\d{1,2}(?:\.\d+)?)$/.exec(s);
  if (m) sec = +m[1] * 3600 + +m[2] * 60 + +m[3];
  else if ((m = /^(\d{1,3}):(\d{1,2}(?:\.\d+)?)$/.exec(s))) sec = +m[1] * 60 + +m[2];
  else if ((m = /^(?:(\d{1,2})\s*h)?\s*(?:(\d{1,3})\s*(?:m|min|'))?\s*(?:(\d{1,2}(?:\.\d+)?)\s*(?:s|seg|"))?$/.exec(s)) && (m[1] || m[2] || m[3])) {
    sec = (+m[1] || 0) * 3600 + (+m[2] || 0) * 60 + (+m[3] || 0);
  }
  if (sec == null) return null;
  // mm:ss y h:mm:ss válidos: minutos y segundos < 60 (salvo mm en mm:ss).
  if (m && s.includes(':')) {
    const parts = s.split(':').map(Number);
    if (parts.slice(1).some((p) => p >= 60)) return null;
  }
  sec = Math.round(sec);
  return sec > 0 && sec <= MAX_SEC ? sec : null;
}

function fmtTime(sec) {
  if (sec == null) return '';
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  const s = sec % 60;
  const p = (n) => String(n).padStart(2, '0');
  return h ? `${h}:${p(m)}:${p(s)}` : `${m}:${p(s)}`;
}

function statusOf(text) {
  const t = String(text || '').trim().toLowerCase();
  return STATUS_WORDS[t] || null;
}

/**
 * Texto pegado (de la planilla del cronometraje, Excel o escrito a mano):
 * una línea por corredor con dorsal y tiempo (o DNF/DNS/DQ), en cualquier
 * orden y separado por espacio, tab, ; , o |.
 * → { rows: [{ line, bib, timeSec, status }], skipped: [{ line, text, reason }] }
 */
function parseResultsText(text) {
  const rows = [];
  const skipped = [];
  const seen = new Map();
  String(text || '').split(/\r?\n/).forEach((raw, i) => {
    const line = raw.trim();
    if (!line) return;
    const cells = line.split(/[\t;,|]+|\s{1,}/).map((c) => c.trim()).filter(Boolean);
    let bib = null;
    let timeSec = null;
    let status = null;
    for (let k = 0; k < cells.length; k++) {
      const c = cells[k];
      const two = k + 1 < cells.length ? `${c} ${cells[k + 1]}` : null;
      const st = statusOf(c) || (two && statusOf(two));
      if (st && !status) { status = st; continue; }
      if (bib == null && /^#?\d{1,5}$/.test(c)) { bib = parseInt(c.replace('#', ''), 10); continue; }
      if (timeSec == null && /[:hms']/.test(c)) timeSec = parseTime(c);
    }
    const label = line.slice(0, 80);
    if (bib == null) {
      // Encabezados ("Dorsal  Tiempo") no son error.
      if (timeSec != null || status || !/dorsal|bib|tiempo|time/i.test(line)) skipped.push({ line: i + 1, text: label, reason: 'sin dorsal' });
      return;
    }
    if (timeSec == null && !status) { skipped.push({ line: i + 1, text: label, reason: 'sin tiempo' }); return; }
    const row = { line: i + 1, bib, timeSec: status ? null : timeSec, status: status || 'finished' };
    if (seen.has(bib)) {
      skipped.push({ line: seen.get(bib).line, text: `dorsal ${bib}`, reason: 'repetido: vale la última línea' });
      rows.splice(rows.indexOf(seen.get(bib)), 1);
    }
    seen.set(bib, row);
    rows.push(row);
  });
  return { rows, skipped };
}

/** Ritmo en min/km (decimal) o null. */
function paceOf(timeSec, km) {
  return timeSec && km > 0 ? Math.round((timeSec / 60 / km) * 100) / 100 : null;
}

/**
 * Clasificación por categoría. `registrations`: confirmadas (lean) con
 * `result`. Empates: misma posición. Los que no terminaron van al final sin
 * puesto. → [{ category: {_id, name, distanceKm}, finished, rows: [...] }]
 */
function rankResults(event, registrations, { withPrivate = false } = {}) {
  const byCat = new Map((event.categories || []).map((c) => [String(c._id), { category: { _id: c._id, name: c.name, distanceKm: c.distanceKm || 0 }, rows: [] }]));
  for (const r of registrations) {
    const res = r.result;
    if (!res?.status) continue;
    const bucket = byCat.get(String(r.category));
    if (!bucket) continue;
    bucket.rows.push({
      ...(withPrivate ? { _id: r._id, code: r.code, source: res.source || null } : {}),
      bib: r.bib,
      name: r.data?.fullName || '',
      gender: r.data?.gender || null,
      status: res.status,
      statusLabel: STATUS_LABEL[res.status],
      timeSec: res.status === 'finished' ? res.timeSec : null,
      time: res.status === 'finished' ? fmtTime(res.timeSec) : '',
      pace: res.status === 'finished' ? paceOf(res.timeSec, bucket.category.distanceKm) : null,
    });
  }
  const out = [];
  for (const b of byCat.values()) {
    const done = b.rows.filter((r) => r.status === 'finished' && r.timeSec).sort((a, c) => a.timeSec - c.timeSec || (a.bib || 0) - (c.bib || 0));
    const rest = b.rows.filter((r) => !(r.status === 'finished' && r.timeSec)).sort((a, c) => (a.bib || 0) - (c.bib || 0));
    const genderSeen = {};
    let prev = null;
    done.forEach((r, i) => {
      r.position = prev && prev.timeSec === r.timeSec ? prev.position : i + 1;
      r.gap = i === 0 ? 0 : r.timeSec - done[0].timeSec;
      if (r.gender) {
        const g = (genderSeen[r.gender] = genderSeen[r.gender] || { n: 0, last: null });
        g.n += 1;
        r.genderPosition = g.last && g.last.timeSec === r.timeSec ? g.last.genderPosition : g.n;
        g.last = r;
      }
      prev = r;
    });
    out.push({ category: b.category, finished: done.length, rows: [...done, ...rest] });
  }
  return out;
}

module.exports = { STATUSES, STATUS_LABEL, parseTime, fmtTime, parseResultsText, rankResults, paceOf };
