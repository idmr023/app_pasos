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

  // 2. Enlaces de entrada: atleta → en Android, la sección "Descargar" (o
  //    Play Store directo); si no, la app web. Coach → app web con
  //    ?entrada=coach (abre el login del Panel del coach). "web" → app web.
  var app = cfg.appUrl || 'https://app-pasos-za8s.onrender.com/';
  var isAndroid = /Android/i.test(navigator.userAgent);
  var apk = cfg.androidUrl || '';
  var isStore = /play\.google\.com/.test(apk);
  var links = document.querySelectorAll('[data-entry]');
  for (var i = 0; i < links.length; i++) {
    var a = links[i];
    var entry = a.getAttribute('data-entry');
    if (entry === 'coach') {
      a.href = app + (app.indexOf('?') >= 0 ? '&' : '?') + 'entrada=coach';
    } else if (entry === 'athlete' && isAndroid && apk) {
      a.href = isStore ? apk : '#descargar';
    } else {
      a.href = app;
    }
  }
  var note = document.getElementById('app-note');
  if (note && isAndroid && apk) {
    note.textContent = '"Soy atleta" te lleva a descargar la app. El panel del coach se usa en la computadora.';
  }

  // Sección "Descargar": solo si hay enlace de la app.
  var dl = document.getElementById('descargar');
  if (dl && apk) {
    dl.hidden = false;
    var only = document.querySelectorAll('[data-android-only]');
    for (var j = 0; j < only.length; j++) only[j].hidden = false;
    var btn = document.getElementById('apk-link');
    if (btn) {
      btn.href = apk;
      if (isStore) btn.textContent = 'Abrir en Play Store';
    }
    var meta = [];
    if (cfg.androidVersion) meta.push('Versión ' + cfg.androidVersion);
    if (cfg.androidSize) meta.push(cfg.androidSize);
    var m = document.getElementById('apk-meta');
    if (m) m.textContent = meta.join(' · ');
    if (cfg.androidSha256 && !isStore) {
      var h = document.getElementById('apk-hash');
      var row = document.getElementById('apk-hash-row');
      if (h && row) { h.textContent = cfg.androidSha256; row.hidden = false; }
    }
  }

  // 3. Año del pie.
  var y = document.getElementById('year');
  if (y) y.textContent = new Date().getFullYear();
})();
