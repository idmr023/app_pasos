// Correos de la inscripción a un evento (Sprint 6): inscrito, comprobante
// recibido, confirmado, rechazado y anulado. Puras: devuelven
// { subject, html, text }; el envío está en services/mailer.js.
// Todo el texto del usuario o del organizador se escapa.

const METHOD_LABEL = { yape: 'Yape', plin: 'Plin', transferencia: 'Transferencia', efectivo: 'Efectivo' };

function esc(v) {
  return String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

function fmtDate(d) {
  return new Date(d).toLocaleString('es-PE', { timeZone: 'America/Lima', weekday: 'long', day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' });
}

const money = (n) => (n > 0 ? `S/ ${Number(n).toFixed(2)}` : 'Gratis');

const KINDS = {
  registered: { subject: 'Recibimos tu inscripción', lead: 'Recibimos tu inscripción.' },
  payment_received: { subject: 'Recibimos tu comprobante', lead: 'Recibimos tu comprobante de pago. El club lo revisará y te avisaremos cuando tu inscripción esté confirmada.' },
  confirmed: { subject: '¡Inscripción confirmada!', lead: '¡Tu inscripción está confirmada! Nos vemos en la partida.' },
  rejected: { subject: 'Revisa tu pago', lead: 'El club no pudo validar tu pago.' },
  cancelled: { subject: 'Inscripción anulada', lead: 'El club anuló tu inscripción. Si crees que es un error, escríbele al organizador.' },
};

/**
 * kind: registered | payment_received | confirmed | rejected | cancelled
 * reg: inscripción (con data.fullName, code, status, amount, bib, note)
 * event: { title, date, place, payment, categories }
 * url: enlace a la inscripción (/e/:slug/r/:code)
 */
function registrationEmail(kind, { reg, event, url }) {
  const k = KINDS[kind];
  if (!k) throw new Error(`Correo desconocido: ${kind}`);
  const cat = (event.categories || []).find((c) => String(c._id) === String(reg.category));
  const first = String(reg.data?.fullName || '').split(/\s+/)[0] || '';
  const lines = [];
  const html = [];
  const add = (label, value) => {
    if (value == null || value === '') return;
    lines.push(`${label}: ${value}`);
    html.push(`<tr><td style="color:#8a8a8f;padding:4px 12px 4px 0">${esc(label)}</td><td style="padding:4px 0"><b>${esc(value)}</b></td></tr>`);
  };
  add('Evento', event.title);
  add('Fecha', fmtDate(event.date));
  add('Lugar', event.place);
  add('Categoría', cat ? `${cat.name}${cat.distanceKm ? ` (${cat.distanceKm} km)` : ''}` : '');
  add('Código', reg.code);
  if (reg.bib) add('Dorsal', reg.bib);

  const extra = [];
  const extraText = [];
  const needsPay = (kind === 'registered' && reg.status === 'pending_payment') || kind === 'rejected';
  if (kind === 'rejected' && reg.note) {
    extra.push(`<p>Motivo: <b>${esc(reg.note)}</b></p>`);
    extraText.push(`Motivo: ${reg.note}`);
  }
  if (needsPay && reg.amount > 0) {
    const p = event.payment || {};
    const methods = (p.methods || []).map((m) => METHOD_LABEL[m] || m).join(' / ');
    const to = p.phone ? `${methods} al ${p.phone}${p.holderName ? ` (${p.holderName})` : ''}` : methods;
    extra.push(`<p>Para confirmar tu cupo paga <b>${esc(money(reg.amount))}</b>${to ? ` por ${esc(to)}` : ''} y sube el comprobante en el enlace de abajo.</p>`);
    extraText.push(`Para confirmar tu cupo paga ${money(reg.amount)}${to ? ` por ${to}` : ''} y sube el comprobante en: ${url}`);
    if (p.instructions) {
      extra.push(`<p style="color:#8a8a8f;white-space:pre-wrap">${esc(p.instructions)}</p>`);
      extraText.push(p.instructions);
    }
  }
  if (kind === 'confirmed') {
    extra.push('<p>Lleva tu código o el QR (está en el enlace) para recoger tu kit.</p>');
    extraText.push('Lleva tu código o el QR (está en el enlace) para recoger tu kit.');
  }

  const subject = `${k.subject} · ${event.title}`;
  const text = [`Hola ${first},`, '', k.lead, '', ...lines, '', ...extraText, '', `Ver mi inscripción: ${url}`, '', 'Guarda tu código: con él y tu documento consultas tu inscripción.'].join('\n');
  const body = `<!doctype html><html><body style="margin:0;background:#f4f4f5;font-family:Arial,Helvetica,sans-serif;color:#111">
<div style="max-width:560px;margin:0 auto;padding:24px">
<div style="background:#0b0b0c;color:#fff;padding:16px 20px;border-radius:4px 4px 0 0;font-weight:bold">${esc(event.title)}</div>
<div style="background:#fff;padding:20px;border-radius:0 0 4px 4px">
<p>Hola ${esc(first)},</p>
<p>${esc(k.lead)}</p>
<table style="font-size:14px;border-collapse:collapse">${html.join('')}</table>
${extra.join('\n')}
<p style="margin:24px 0"><a href="${esc(url)}" style="background:#ff5a1f;color:#fff;text-decoration:none;padding:12px 18px;border-radius:4px;font-weight:bold">Ver mi inscripción</a></p>
<p style="font-size:12px;color:#8a8a8f">Guarda tu código: con él y tu documento consultas tu inscripción. Recibes este correo porque te inscribiste en este evento.</p>
</div></div></body></html>`;
  return { subject, html: body, text };
}

module.exports = { registrationEmail, esc };
