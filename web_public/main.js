// Web pública (Sprint 10): despierta el backend, adapta "Soy atleta" al
// celular y pone el año. Sin dependencias. Ver docs/PUBLIC_WEB.md.
(function () {
  var cfg = window.PASOS_CONFIG || {};

  // 1. Despertar el backend (Render gratis tarda 30–60 s en arrancar).
  if (cfg.apiUrl) {
    try {
      fetch(cfg.apiUrl.replace(/\/$/, '') + '/health', { mode: 'no-cors', cache: 'no-store', keepalive: true }).catch(function () {});
    } catch (e) { /* sin red: no pasa nada */ }
  }

  // 2. Enlaces de entrada: atleta → app del celular (si hay enlace) o app web;
  //    coach → app web con ?entrada=coach (abre el login del Panel del coach).
  var app = cfg.appUrl || 'https://app-pasos-za8s.onrender.com/';
  var isAndroid = /Android/i.test(navigator.userAgent);
  var links = document.querySelectorAll('[data-entry]');
  for (var i = 0; i < links.length; i++) {
    var a = links[i];
    if (a.getAttribute('data-entry') === 'coach') {
      a.href = app + (app.indexOf('?') >= 0 ? '&' : '?') + 'entrada=coach';
    } else {
      a.href = isAndroid && cfg.androidUrl ? cfg.androidUrl : app;
    }
  }
  var note = document.getElementById('app-note');
  if (note && isAndroid && cfg.androidUrl) {
    note.textContent = '"Soy atleta" te lleva a descargar la app. El panel del coach se usa en la computadora.';
  }

  // 3. Año del pie.
  var y = document.getElementById('year');
  if (y) y.textContent = new Date().getFullYear();
})();
