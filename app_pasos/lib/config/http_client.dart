import 'dart:async';

import 'package:http/http.dart' as http;

/// Cliente HTTP compartido por toda la app.
///
/// Antes cada llamada usaba `http.get(...)`/`http.post(...)`, que abre una
/// conexión nueva (DNS + TCP + TLS) y la cierra al terminar. Contra Render,
/// y más con datos móviles, eso suma ~0,5–1 s a CADA petición. Este cliente
/// mantiene la conexión abierta (keep-alive) y la reutiliza.
///
/// Una conexión reutilizada puede haber sido cerrada por el servidor justo
/// antes de usarla; en ese caso las peticiones de solo lectura (GET/HEAD) se
/// reintentan una vez con una conexión nueva. POST/PUT/DELETE no se
/// reintentan solos para no duplicar acciones.
final http.Client apiHttp = _RetryingClient(http.Client());

/// Solo para tests: envuelve [inner] con la misma lógica de reintento.
http.Client retryingClientForTest(http.Client inner) => _RetryingClient(inner);

class _RetryingClient extends http.BaseClient {
  _RetryingClient(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final safeToRetry = request is http.Request &&
        (request.method == 'GET' || request.method == 'HEAD');
    if (!safeToRetry) return _inner.send(request);

    final copy = _copy(request);
    try {
      return await _inner.send(request);
    } on http.ClientException {
      return _inner.send(copy);
    }
  }

  http.Request _copy(http.Request r) {
    final c = http.Request(r.method, r.url)
      ..headers.addAll(r.headers)
      ..followRedirects = r.followRedirects
      ..maxRedirects = r.maxRedirects
      ..persistentConnection = r.persistentConnection;
    if (r.bodyBytes.isNotEmpty) c.bodyBytes = r.bodyBytes;
    return c;
  }

  @override
  void close() => _inner.close();
}
