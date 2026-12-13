// Eventos de clubes con inscripción (fase 2 del Panel): validación del evento
// y de cada inscripción, cupos, dorsales y exportación a CSV. Funciones puras
// (sin base de datos). Ver docs/PANEL.md.

const { normalizeLocation } = require('./outingSchedule');

const EVENT_STATUSES = ['draft', 'published', 'closed', 'cancelled'];
const REG_STATUSES = ['pending_payment', 'payment_review', 'confirmed', 'rejected', 'cancelled'];
// Estas ocupan cupo (las rechazadas y canceladas lo liberan).
const ACTIVE_REG_STATUSES = ['pending_payment', 'payment_review', 'confirmed'];
const PAYMENT_METHODS = ['yape', 'plin', 'transferencia', 'efectivo'];
const DOC_TYPES = ['DNI', 'CE', 'PASAPORTE'];
const GENDERS = ['F', 'M', 'X'];
const DEFAULT_SHIRT_SIZES = ['XS', 'S', 'M', 'L', 'XL', 'XXL'];
const FIELD_TYPES = ['text', 'number', 'select', 'checkbox'];
const MAX_CATEGORIES = 10;
const MAX_CUSTOM_FIELDS = 10;

const STATUS_LABELS = {
  pending_payment: 'Pendiente de pago',
  payment_review: 'Pago por revisar',
  confirmed: 'Confirmada',
  rejected: 'Rechazada',
  cancelled: 'Cancelada',
};

const DEFAULT_WAIVER =
  'Declaro estar en buenas condiciones de salud para participar y asumo los riesgos propios de la actividad. ' +
  'Libero al club organizador de responsabilidad por lesiones o accidentes que no se deban a su negligencia. ' +
  'Autorizo el uso de fotos y videos del evento en las redes del club.';

const PRIVACY_TEXT =
  'Autorizo al club organizador a tratar mis datos personales solo para gestionar mi inscripción, ' +
  'comunicarse conmigo sobre el evento y contactar a mi contacto de emergencia si fuera necesario ' +
  '(Ley N.° 29733, Ley de Protección de Datos Personales). Puedo pedir su acceso, corrección o eliminación al club.';

function badRequest(msg) {
  return Object.assign(new Error(msg), { status: 400 });
}

const str = (v, max) => String(v ?? '').trim().slice(0, max);
const num = (v) => (v === '' || v == null ? NaN : Number(v));
const date = (v) => (v && !Number.isNaN(Date.parse(v)) ? new Date(v) : null);
const round2 = (n) => Math.round(n * 100) / 100;

/** Código legible sin caracteres ambiguos (0/O, 1/I/L). */
const CODE_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
function randomCode(len = 8, rnd = Math.random) {
  let s = '';
  for (let i = 0; i < len; i++) s += CODE_ALPHABET[Math.floor(rnd() * CODE_ALPHABET.length)];
  return s;
}

function slugKey(label, i) {
  const base = String(label || '')
    .normalize('NFD').replace(/[̀-ͯ]/g, '')
    .toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, '').slice(0, 24);
  return base || `campo_${i + 1}`;
}

/**
 * Limpia los datos de un evento que manda el organizador. Con `partial`, solo
 * los campos presentes. Lanza 400 si algo no es válido.
 */
function normalizeEventInput(body = {}, { partial = false } = {}) {
  const out = {};
  const has = (k) => !partial || body[k] !== undefined;

  if (has('title')) {
    out.title = str(body.title, 80);
    if (out.title.length < 3) throw badRequest('El nombre del evento debe tener al menos 3 caracteres');
  }
  if (has('description')) out.description = str(body.description, 2000);
  if (has('date')) {
    out.date = date(body.date);
    if (!out.date) throw badRequest('Fecha del evento inválida');
  }
  if (has('place')) out.place = str(body.place, 120);
  if (has('location')) out.location = normalizeLocation(body.location) || undefined;
  if (body.registrationClosesAt !== undefined) {
    out.registrationClosesAt = body.registrationClosesAt ? date(body.registrationClosesAt) : null;
  }

  if (has('categories')) {
    const list = Array.isArray(body.categories) ? body.categories : [];
    if (!list.length) throw badRequest('Agrega al menos una categoría (ej. 5K, 10K)');
    if (list.length > MAX_CATEGORIES) throw badRequest(`Máximo ${MAX_CATEGORIES} categorías`);
    const names = new Set();
    out.categories = list.map((c) => {
      const name = str(c?.name, 30);
      if (!name) throw badRequest('Cada categoría necesita un nombre');
      if (names.has(name.toLowerCase())) throw badRequest(`Categoría repetida: ${name}`);
      names.add(name.toLowerCase());
      const price = num(c.price);
      const capacity = Math.floor(num(c.capacity));
      const km = num(c.distanceKm);
      const minAge = Math.floor(num(c.minAge));
      const bibStart = Math.floor(num(c.bibStart));
      return {
        ...(c._id ? { _id: c._id } : {}),
        name,
        distanceKm: Number.isFinite(km) && km > 0 ? Math.min(400, round2(km)) : 0,
        price: Number.isFinite(price) && price > 0 ? Math.min(10000, round2(price)) : 0,
        capacity: Number.isFinite(capacity) && capacity > 0 ? Math.min(20000, capacity) : 0,
        minAge: Number.isFinite(minAge) && minAge > 0 ? Math.min(99, minAge) : 0,
        bibStart: Number.isFinite(bibStart) && bibStart > 0 ? Math.min(99999, bibStart) : null,
      };
    });
  }

  if (has('payment')) {
    const p = body.payment || {};
    const methods = (Array.isArray(p.methods) ? p.methods : []).filter((m) => PAYMENT_METHODS.includes(m));
    out.payment = {
      methods: methods.length ? [...new Set(methods)] : ['yape'],
      phone: str(p.phone, 15).replace(/[^\d+ ]/g, ''),
      holderName: str(p.holderName, 60),
      instructions: str(p.instructions, 500),
    };
  }

  if (has('askShirtSize')) out.askShirtSize = Boolean(body.askShirtSize);
  if (has('shirtSizes')) {
    const sizes = (Array.isArray(body.shirtSizes) ? body.shirtSizes : []).map((s) => str(s, 8)).filter(Boolean);
    out.shirtSizes = sizes.length ? [...new Set(sizes)].slice(0, 10) : DEFAULT_SHIRT_SIZES;
  }

  if (has('customFields')) {
    const list = Array.isArray(body.customFields) ? body.customFields : [];
    if (list.length > MAX_CUSTOM_FIELDS) throw badRequest(`Máximo ${MAX_CUSTOM_FIELDS} preguntas extra`);
    const keys = new Set();
    out.customFields = list.map((f, i) => {
      const label = str(f?.label, 80);
      if (!label) throw badRequest('Cada pregunta extra necesita un texto');
      const type = FIELD_TYPES.includes(f.type) ? f.type : 'text';
      let key = str(f.key, 30) || slugKey(label, i);
      while (keys.has(key)) key = `${key}_${i + 1}`;
      keys.add(key);
      const options = type === 'select'
        ? [...new Set((Array.isArray(f.options) ? f.options : []).map((o) => str(o, 40)).filter(Boolean))].slice(0, 15)
        : [];
      if (type === 'select' && options.length < 2) throw badRequest(`"${label}": agrega al menos 2 opciones`);
      return { key, label, type, required: Boolean(f.required), options };
    });
  }

  if (has('waiver')) out.waiver = str(body.waiver, 3000) || DEFAULT_WAIVER;
  if (body.status !== undefined) {
    if (!EVENT_STATUSES.includes(body.status)) throw badRequest('Estado inválido');
    out.status = body.status;
  }
  return out;
}

/** ¿Por qué no se puede inscribir ahora? null si sí se puede. */
function registrationBlocker(event, now = new Date()) {
  if (event.status === 'cancelled') return 'El evento fue cancelado';
  if (event.status === 'draft') return 'Las inscripciones aún no están abiertas';
  if (event.status === 'closed') return 'Las inscripciones están cerradas';
  const closes = event.registrationClosesAt || event.date;
  if (closes && now > new Date(closes)) return 'Las inscripciones están cerradas';
  return null;
}

/** Cupos libres por categoría: `counts` = { [categoryId]: inscritos activos }. null = sin límite. */
function spotsLeft(category, counts = {}) {
  if (!category.capacity) return null;
  return Math.max(0, category.capacity - (counts[String(category._id)] || 0));
}

function ageOn(birth, on) {
  let age = on.getUTCFullYear() - birth.getUTCFullYear();
  const m = on.getUTCMonth() - birth.getUTCMonth();
  if (m < 0 || (m === 0 && on.getUTCDate() < birth.getUTCDate())) age--;
  return age;
}

const DOC_RULES = {
  DNI: [/^\d{8}$/, 'El DNI debe tener 8 dígitos'],
  CE: [/^[A-Z0-9]{9,12}$/, 'El carné de extranjería debe tener de 9 a 12 caracteres'],
  PASAPORTE: [/^[A-Z0-9]{6,12}$/, 'El pasaporte debe tener de 6 a 12 letras o números'],
};

/**
 * Valida y limpia una inscripción del formulario público. Devuelve
 * { category, data } o lanza 400 con el primer error (mensaje para la persona).
 */
function validateRegistration(event, body = {}, counts = {}) {
  const category = (event.categories || []).find((c) => String(c._id) === String(body.categoryId));
  if (!category) throw badRequest('Elige una categoría');
  const left = spotsLeft(category, counts);
  if (left === 0) throw badRequest(`La categoría ${category.name} ya no tiene cupos`);

  const fullName = str(body.fullName, 80).replace(/\s+/g, ' ');
  if (fullName.length < 5 || !fullName.includes(' ')) throw badRequest('Escribe tu nombre y apellido');

  const docType = DOC_TYPES.includes(body.docType) ? body.docType : 'DNI';
  const docNumber = str(body.docNumber, 20).toUpperCase().replace(/[\s.-]/g, '');
  const [re, msg] = DOC_RULES[docType];
  if (!re.test(docNumber)) throw badRequest(msg);

  const email = str(body.email, 120).toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) throw badRequest('Correo electrónico inválido');

  const phone = str(body.phone, 20).replace(/[\s()-]/g, '');
  if (!/^\+?\d{9,15}$/.test(phone)) throw badRequest('Celular inválido (9 dígitos)');

  const birthDate = date(body.birthDate);
  if (!birthDate) throw badRequest('Fecha de nacimiento inválida');
  const age = ageOn(birthDate, new Date(event.date));
  if (age < 5 || age > 100) throw badRequest('Revisa tu fecha de nacimiento');
  if (category.minAge && age < category.minAge) {
    throw badRequest(`La categoría ${category.name} es desde los ${category.minAge} años (tendrás ${age} el día del evento)`);
  }

  const gender = GENDERS.includes(body.gender) ? body.gender : null;
  if (!gender) throw badRequest('Elige tu sexo (o "Prefiero no decir")');

  const emergencyName = str(body.emergencyName, 80);
  const emergencyPhone = str(body.emergencyPhone, 20).replace(/[\s()-]/g, '');
  if (emergencyName.length < 3) throw badRequest('Escribe el nombre de tu contacto de emergencia');
  if (!/^\+?\d{9,15}$/.test(emergencyPhone)) throw badRequest('Celular del contacto de emergencia inválido');
  if (emergencyPhone === phone) throw badRequest('El contacto de emergencia debe ser otra persona');

  let shirtSize = null;
  if (event.askShirtSize) {
    shirtSize = str(body.shirtSize, 8);
    if (!(event.shirtSizes || DEFAULT_SHIRT_SIZES).includes(shirtSize)) throw badRequest('Elige tu talla de polo');
  }

  const answers = {};
  const given = body.answers || {};
  for (const f of event.customFields || []) {
    let v = given[f.key];
    if (f.type === 'checkbox') v = v === true || v === 'true';
    else if (f.type === 'number') v = v === '' || v == null ? null : Number(v);
    else v = str(v, 300) || null;
    if (f.type === 'number' && v !== null && !Number.isFinite(v)) throw badRequest(`"${f.label}" debe ser un número`);
    if (f.type === 'select' && v !== null && !f.options.includes(v)) throw badRequest(`Elige una opción en "${f.label}"`);
    if (f.required && (v === null || v === false)) throw badRequest(`Responde "${f.label}"`);
    answers[f.key] = v;
  }

  if (body.acceptWaiver !== true) throw badRequest('Debes aceptar el deslinde de responsabilidad');
  if (body.acceptPrivacy !== true) throw badRequest('Debes autorizar el uso de tus datos para la inscripción');

  return {
    category,
    data: { fullName, docType, docNumber, email, phone, birthDate, gender, emergencyName, emergencyPhone, shirtSize, answers },
  };
}

/** Estado inicial: gratis → confirmada; con precio → pendiente de pago. */
function initialStatus(category) {
  return category.price > 0 ? 'pending_payment' : 'confirmed';
}

/**
 * Dorsales para las inscripciones confirmadas que no tienen. Cada categoría
 * empieza en su `bibStart` (o donde terminó la anterior) y no repite números
 * en todo el evento. Orden: por fecha de confirmación (o de inscripción).
 * Devuelve [{ id, bib }].
 */
function assignBibs(categories, registrations) {
  const used = new Set(registrations.filter((r) => r.bib).map((r) => r.bib));
  const out = [];
  let next = 1; // donde empieza la siguiente categoría sin `bibStart`
  for (const cat of categories) {
    const inCat = (r) => String(r.category) === String(cat._id);
    let n = cat.bibStart || next;
    const pending = registrations
      .filter((r) => inCat(r) && r.status === 'confirmed' && !r.bib)
      .sort((a, b) => new Date(a.confirmedAt || a.createdAt) - new Date(b.confirmedAt || b.createdAt));
    const catBibs = registrations.filter((r) => inCat(r) && r.bib).map((r) => r.bib);
    for (const r of pending) {
      while (used.has(n)) n++;
      used.add(n);
      out.push({ id: r._id, bib: n });
      catBibs.push(n);
      n++;
    }
    if (catBibs.length) next = Math.max(next, Math.max(...catBibs) + 1);
  }
  return out;
}

// Excel abre una celda que empieza con = + - @ como fórmula: se antepone '.
function csvCell(v) {
  if (v === null || v === undefined) return '';
  let s = v instanceof Date ? v.toISOString().slice(0, 10) : String(v);
  if (/^[=+\-@\t\r]/.test(s)) s = `'${s}`;
  return /[",\n;]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

/** CSV (UTF-8 con BOM, para que Excel lea las tildes) de las inscripciones. */
function registrationsCsv(event, registrations) {
  const cats = new Map((event.categories || []).map((c) => [String(c._id), c]));
  const custom = event.customFields || [];
  const head = [
    'Código', 'Estado', 'Categoría', 'Dorsal', 'Nombre', 'Tipo doc.', 'Documento', 'Correo', 'Celular',
    'Nacimiento', 'Edad', 'Sexo', ...(event.askShirtSize ? ['Talla'] : []),
    'Contacto de emergencia', 'Celular de emergencia', ...custom.map((f) => f.label),
    'Monto (S/)', 'Método de pago', 'N.° de operación', 'Inscrito el', 'Check-in',
  ];
  const rows = registrations.map((r) => {
    const d = r.data || {};
    const cat = cats.get(String(r.category));
    return [
      r.code, STATUS_LABELS[r.status] || r.status, cat?.name || '', r.bib || '', d.fullName, d.docType, d.docNumber,
      d.email, d.phone, d.birthDate ? new Date(d.birthDate) : '', d.birthDate ? ageOn(new Date(d.birthDate), new Date(event.date)) : '',
      { F: 'Femenino', M: 'Masculino', X: 'Prefiere no decir' }[d.gender] || '',
      ...(event.askShirtSize ? [d.shirtSize || ''] : []),
      d.emergencyName, d.emergencyPhone,
      ...custom.map((f) => {
        const v = d.answers?.[f.key];
        return f.type === 'checkbox' ? (v ? 'Sí' : 'No') : v ?? '';
      }),
      r.amount ? r.amount.toFixed(2) : '0.00', r.payment?.method || '', r.payment?.operationCode || '',
      r.createdAt ? new Date(r.createdAt).toISOString().replace('T', ' ').slice(0, 16) : '',
      r.checkedInAt ? new Date(r.checkedInAt).toISOString().replace('T', ' ').slice(0, 16) : '',
    ];
  });
  return '﻿' + [head, ...rows].map((row) => row.map(csvCell).join(',')).join('\r\n') + '\r\n';
}

/** Resumen para el panel: inscritos por estado y categoría, recaudado y por cobrar. */
function eventStats(event, registrations) {
  const byStatus = Object.fromEntries(REG_STATUSES.map((s) => [s, 0]));
  const byCategory = Object.fromEntries((event.categories || []).map((c) => [String(c._id), { active: 0, confirmed: 0 }]));
  let collected = 0;
  let pending = 0;
  let checkedIn = 0;
  for (const r of registrations) {
    byStatus[r.status] = (byStatus[r.status] || 0) + 1;
    const c = byCategory[String(r.category)];
    if (c && ACTIVE_REG_STATUSES.includes(r.status)) c.active++;
    if (c && r.status === 'confirmed') c.confirmed++;
    if (r.status === 'confirmed') collected += r.amount || 0;
    if (r.status === 'pending_payment' || r.status === 'payment_review') pending += r.amount || 0;
    if (r.checkedInAt) checkedIn++;
  }
  return {
    total: registrations.filter((r) => ACTIVE_REG_STATUSES.includes(r.status)).length,
    byStatus,
    byCategory,
    collected: round2(collected),
    pending: round2(pending),
    checkedIn,
  };
}

module.exports = {
  EVENT_STATUSES, REG_STATUSES, ACTIVE_REG_STATUSES, PAYMENT_METHODS, DOC_TYPES, STATUS_LABELS,
  DEFAULT_WAIVER, PRIVACY_TEXT, DEFAULT_SHIRT_SIZES,
  randomCode, normalizeEventInput, registrationBlocker, spotsLeft, validateRegistration,
  initialStatus, assignBibs, registrationsCsv, eventStats, ageOn,
};
