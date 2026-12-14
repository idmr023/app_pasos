// Configuración de la web pública (Sprint 10). Cambia estos valores al
// publicar: no hace falta tocar el HTML. Ver docs/PUBLIC_WEB.md.
window.PASOS_CONFIG = {
  // Backend (Render). Se le hace un ping al abrir la página para que despierte
  // mientras la persona lee (el plan gratis se duerme tras 15 min).
  apiUrl: 'https://app-pasos-za8s.onrender.com/api',
  // App web (Flutter): la sirve el backend de Render en su raíz
  // (backend/scripts/build-web.sh). Cambia si el backend usa otro dominio.
  appUrl: 'https://app-pasos-za8s.onrender.com/',
  // Descarga de la app para el celular: enlace de Play Store o del .apk.
  // Vacío = en el celular también se abre la app web.
  androidUrl: '',
};
