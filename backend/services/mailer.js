// Envío de correos transaccionales por la API HTTP del proveedor (sin
// dependencias). Opcional: si no hay clave configurada, no se envía nada y la
// app funciona igual. Nunca lanza: un correo que falla no rompe la inscripción.
//
// Variables de entorno (Render → Environment):
//   EMAIL_PROVIDER   brevo | resend           (por defecto: el que tenga clave)
//   BREVO_API_KEY    clave de Brevo (300 correos/día gratis; basta verificar el remitente)
//   RESEND_API_KEY   clave de Resend (necesita un dominio verificado)
//   EMAIL_FROM       remitente verificado, p. ej. inscripciones@tudominio.pe
//   EMAIL_FROM_NAME  nombre del remitente (por defecto "HybridPace")
// Ver docs/PANEL.md (Sprint 6).

const TIMEOUT_MS = 8000;

function config(env = process.env) {
  const provider = (env.EMAIL_PROVIDER || (env.BREVO_API_KEY ? 'brevo' : env.RESEND_API_KEY ? 'resend' : '')).toLowerCase();
  const key = provider === 'brevo' ? env.BREVO_API_KEY : provider === 'resend' ? env.RESEND_API_KEY : '';
  return { provider, key, from: env.EMAIL_FROM || '', fromName: env.EMAIL_FROM_NAME || 'HybridPace' };
}

function isEmailEnabled(env = process.env) {
  const c = config(env);
  return Boolean(c.provider && c.key && c.from);
}

/** Cuerpo de la petición para cada proveedor (puro, para tests). */
function buildRequest({ to, subject, html, text, replyTo }, c) {
  if (c.provider === 'brevo') {
    return {
      url: 'https://api.brevo.com/v3/smtp/email',
      headers: { 'api-key': c.key, 'content-type': 'application/json', accept: 'application/json' },
      body: {
        sender: { email: c.from, name: c.fromName },
        to: [{ email: to }],
        subject,
        htmlContent: html,
        textContent: text,
        ...(replyTo ? { replyTo: { email: replyTo } } : {}),
      },
    };
  }
  return {
    url: 'https://api.resend.com/emails',
    headers: { authorization: `Bearer ${c.key}`, 'content-type': 'application/json' },
    body: { from: `${c.fromName} <${c.from}>`, to: [to], subject, html, text, ...(replyTo ? { reply_to: replyTo } : {}) },
  };
}

/**
 * Envía un correo. → { sent: true } | { sent: false, reason }.
 * `fetchImpl` permite probar sin red.
 */
async function sendEmail(msg, { env = process.env, fetchImpl = globalThis.fetch } = {}) {
  const c = config(env);
  if (!isEmailEnabled(env)) return { sent: false, reason: 'disabled' };
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(String(msg.to || ''))) return { sent: false, reason: 'bad-address' };
  const req = buildRequest(msg, c);
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), TIMEOUT_MS);
  try {
    const r = await fetchImpl(req.url, { method: 'POST', headers: req.headers, body: JSON.stringify(req.body), signal: ctrl.signal });
    if (!r.ok) {
      // Sin la dirección ni el contenido en el log (datos personales).
      console.warn(`[mailer] ${c.provider} respondió ${r.status}`);
      return { sent: false, reason: `http-${r.status}` };
    }
    return { sent: true };
  } catch (e) {
    console.warn(`[mailer] ${c.provider} no respondió: ${e.name}`);
    return { sent: false, reason: 'network' };
  } finally {
    clearTimeout(timer);
  }
}

module.exports = { sendEmail, isEmailEnabled, buildRequest, config };
