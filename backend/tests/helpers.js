// Utilidades para tests: recorridos sintéticos en Lima.
const LAT0 = -12.1;
const LNG0 = -77.03;
const M_PER_DEG_LAT = 111195; // haversine con R = 6371 km

/**
 * Recorrido recto hacia el norte. `segments` = [{ meters, secPerKm }]; un
 * punto cada `stepM` metros.
 */
function straightTrack(segments, { stepM = 10, start = Date.UTC(2026, 11, 1, 11, 0, 0), lng = LNG0 } = {}) {
  const pts = [];
  let d = 0;
  let t = start;
  pts.push({ latitude: LAT0, longitude: lng, timestamp: new Date(t), accuracy: 5 });
  for (const seg of segments) {
    const n = Math.round(seg.meters / stepM);
    for (let i = 0; i < n; i++) {
      d += stepM;
      t += (stepM / 1000) * seg.secPerKm * 1000;
      pts.push({ latitude: LAT0 + d / M_PER_DEG_LAT, longitude: lng, timestamp: new Date(t), accuracy: 5 });
    }
  }
  return pts;
}

function latAt(meters) {
  return LAT0 + meters / M_PER_DEG_LAT;
}

module.exports = { straightTrack, latAt, LAT0, LNG0 };
