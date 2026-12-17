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
  // Vacío = en el celular también se abre la app web y no se muestra la
  // sección "Descargar". Con GitHub Releases (repo público) este enlace no
  // cambia entre versiones:
  // https://github.com/idmr023/app_pasos/releases/latest/download/hybridpace.apk
  androidUrl: '',
  // Datos que se muestran junto al botón (opcionales). Actualizar en cada
  // versión: androidSha256 = salida de `certutil -hashfile hybridpace.apk SHA256`.
  androidVersion: '1.0.0',
  androidSize: '51 MB',
  androidSha256: 'cd3ac5eea21340017932ed945ca8147745b204ad98d84f6b79232e22d35de347',
};
