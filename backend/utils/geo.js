// Utilidades geográficas puras (sin dependencias), compartidas por
// finalizeTracking, récords, segmentos y el export al data lake.

const R = 6371000;
const toRad = (d) => (d * Math.PI) / 180;

/** Distancia en metros entre dos coordenadas. */
function haversine(lat1, lng1, lat2, lng2) {
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) *
    Math.sin(dLng / 2) * Math.sin(dLng / 2);
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

/** Largo (m) de una polilínea [[lat, lng], ...]. */
function polylineLength(pts) {
  let m = 0;
  for (let i = 1; i < pts.length; i++) {
    m += haversine(pts[i - 1][0], pts[i - 1][1], pts[i][0], pts[i][1]);
  }
  return m;
}

/** Caja envolvente { minLat, maxLat, minLng, maxLng } de [[lat, lng], ...]. */
function bbox(pts) {
  let minLat = Infinity; let maxLat = -Infinity; let minLng = Infinity; let maxLng = -Infinity;
  for (const [lat, lng] of pts) {
    if (lat < minLat) minLat = lat;
    if (lat > maxLat) maxLat = lat;
    if (lng < minLng) minLng = lng;
    if (lng > maxLng) maxLng = lng;
  }
  return { minLat, maxLat, minLng, maxLng };
}

function bboxIntersects(a, b, marginDeg = 0) {
  return !(a.maxLat + marginDeg < b.minLat || b.maxLat + marginDeg < a.minLat ||
    a.maxLng + marginDeg < b.minLng || b.maxLng + marginDeg < a.minLng);
}

module.exports = { haversine, polylineLength, bbox, bboxIntersects };
