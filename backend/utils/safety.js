// SOS: contactos de emergencia. Puro y compartido con la app
// (lib/utils/safety.dart replica normalizePhone).

const MAX_CONTACTS = 3;
const DEFAULT_COUNTRY = '51'; // Perú

/**
 * Normaliza un teléfono al formato que usa wa.me: solo dígitos con código de
 * país. 9 dígitos que empiezan en 9 → celular peruano (+51). Devuelve '' si
 * no parece un número válido.
 */
function normalizePhone(raw, defaultCountry = DEFAULT_COUNTRY) {
  let d = String(raw || '').replace(/[^\d+]/g, '');
  if (d.startsWith('+')) d = d.slice(1);
  else if (d.startsWith('00')) d = d.slice(2);
  d = d.replace(/\D/g, '');
  if (d.length === 9 && d.startsWith('9') && defaultCountry) d = defaultCountry + d;
  return d.length >= 10 && d.length <= 15 ? d : '';
}

/** Lista limpia de contactos (máx. 3, sin teléfonos repetidos). Lanza Error si alguno es inválido. */
function normalizeContacts(list) {
  if (!Array.isArray(list)) throw new Error('Contactos inválidos');
  const out = [];
  for (const c of list.slice(0, MAX_CONTACTS + 5)) {
    const name = String(c?.name || '').replace(/\s+/g, ' ').trim().slice(0, 40);
    const phone = normalizePhone(c?.phone);
    if (!name && !c?.phone) continue;
    if (!phone) throw new Error(`Teléfono inválido para ${name || 'un contacto'}. Usa el código de país, ej. +51 999 888 777`);
    if (out.some((o) => o.phone === phone)) continue;
    out.push({ name: name || 'Contacto', phone });
  }
  if (out.length > MAX_CONTACTS) throw new Error(`Máximo ${MAX_CONTACTS} contactos`);
  return out;
}

const SOS_REASONS = ['manual', 'inactivity', 'fall'];

function mapsUrl(lat, lng) {
  return Number.isFinite(lat) && Number.isFinite(lng) ? `https://maps.google.com/?q=${lat.toFixed(6)},${lng.toFixed(6)}` : null;
}

module.exports = { MAX_CONTACTS, normalizePhone, normalizeContacts, SOS_REASONS, mapsUrl };
