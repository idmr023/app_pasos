// Agregados puros de clubes: ranking interno, meta mensual y reto solidario.

function monthStart(now = new Date(), tzOffsetMin = -300) {
  const l = new Date(now.getTime() + tzOffsetMin * 60000);
  return new Date(Date.UTC(l.getUTCFullYear(), l.getUTCMonth(), 1) - tzOffsetMin * 60000);
}

/**
 * `members` = [{ _id, displayName, username, avatar }], `runs` = carreras del
 * periodo ({ runner, totalDistance }). Ranking por km descendente.
 */
function clubRanking(members, runs) {
  const km = new Map(members.map((m) => [String(m._id), { km: 0, runs: 0 }]));
  for (const r of runs) {
    const cur = km.get(String(r.runner));
    if (!cur) continue;
    cur.km += r.totalDistance || 0;
    cur.runs++;
  }
  return members
    .map((m) => ({
      user: { _id: m._id, name: m.displayName || m.username, avatar: m.avatar },
      km: Math.round(km.get(String(m._id)).km * 100) / 100,
      runs: km.get(String(m._id)).runs,
    }))
    .sort((a, b) => b.km - a.km || a.user.name.localeCompare(b.user.name))
    .map((e, i) => ({ ...e, rank: i + 1 }));
}

function progress(km, goal) {
  const g = goal > 0 ? goal : 0;
  return {
    km: Math.round(km * 100) / 100,
    goalKm: g,
    percent: g ? Math.min(100, Math.round((km / g) * 1000) / 10) : 0,
    completed: g > 0 && km >= g,
  };
}

/** ¿El reto solidario está vigente en `now`? */
function causeActive(cause, now = new Date()) {
  if (!cause?.title || !(cause.goalKm > 0)) return false;
  if (cause.startDate && now < new Date(cause.startDate)) return false;
  if (cause.endDate && now > new Date(cause.endDate)) return false;
  return true;
}

module.exports = { monthStart, clubRanking, progress, causeActive };
