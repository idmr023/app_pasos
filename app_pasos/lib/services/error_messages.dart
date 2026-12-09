import 'dart:async';

/// Convierte errores crudos de red/socket en mensajes comprensibles para
/// quien inicia el tracking. Los errores que no son de conexión se devuelven
/// tal cual (sin el prefijo "Exception: ").
String friendlyTrackingError(Object error) {
  final raw = error.toString().replaceFirst(RegExp(r'^Exception: '), '');

  if (error is TimeoutException) {
    return 'El servidor tardó demasiado en responder. Revisa tu conexión e inténtalo de nuevo.';
  }

  if (raw.contains('NAME_REQUIRED')) {
    return 'Escribe tu nombre (mínimo 2 letras) para entrar a la sala.';
  }

  final lower = raw.toLowerCase();
  const connectionHints = [
    'socketexception',
    'clientexception',
    'handshakeexception',
    'connection refused',
    'connection closed',
    'failed host lookup',
    'network is unreachable',
  ];
  if (connectionHints.any(lower.contains)) {
    return 'No se pudo conectar con el servidor. Revisa tu internet y que el backend esté activo.';
  }

  return raw;
}
