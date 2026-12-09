import 'dart:async';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:socket_io_client/socket_io_client.dart' as io_client;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../config/api.dart';

/// Servicio singleton para la conexión Socket.IO del tracking en vivo.
///
/// El backend usa Socket.IO (no WebSocket crudo), por eso se usa
/// `socket_io_client`. La autenticación se envía en `auth.token` y el
/// roomCode/isRunner en los query params, tal como espera `server.js`.
///
/// Los puntos GPS del corredor ya NO van por aquí: los sube
/// `LocationUploader` por HTTP (más estable con datos móviles). El socket
/// queda para recibir ubicaciones (espectadores), chat y ánimos.
class WebSocketService {
  static final WebSocketService _instance = WebSocketService._internal();
  factory WebSocketService() => _instance;
  WebSocketService._internal();

  io_client.Socket? _socket;
  bool _isConnected = false;
  final _storage = const FlutterSecureStorage();
  String? _roomCode;
  bool _isRunner = false;
  String? _guestName;
  Future<void>? _connecting;
  String? _connectingKey;
  int _connectGen = 0;

  bool get isConnected => _isConnected;

  /// Stream de eventos de tracking ya parseados:
  /// {'type': 'locationUpdate'|'chatMessage'|..., 'data': {...}}
  final StreamController<Map<String, dynamic>> _eventsController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get events => _eventsController.stream;

  /// Conecta a la sala. Si ya hay una conexión en curso a la MISMA sala,
  /// se une a esa misma espera en vez de crear un segundo socket (dos
  /// connect() simultáneos disposeaban el socket recién creado y
  /// provocaban el ciclo conectar/desconectar). A otra sala se le da
  /// prioridad a la nueva llamada, que cancela la anterior vía disconnect().
  Future<void> connect({
    required String roomCode,
    bool isRunner = false,
    String? guestName,
    String? spectatorName,
  }) {
    final key = '$roomCode|$isRunner|${guestName ?? ''}|${spectatorName ?? ''}';
    final inFlight = _connecting;
    if (inFlight != null && _connectingKey == key) return inFlight;
    final gen = ++_connectGen;
    final future = _doConnect(
      roomCode: roomCode,
      isRunner: isRunner,
      guestName: guestName,
      spectatorName: spectatorName,
      gen: gen,
    );
    _connecting = future;
    _connectingKey = key;
    // Limpiar el guard cuando termine (éxito o error).
    future.whenComplete(() {
      if (identical(_connecting, future)) {
        _connecting = null;
        _connectingKey = null;
      }
    });
    return future;
  }

  Future<void> _doConnect({
    required String roomCode,
    required bool isRunner,
    String? guestName,
    String? spectatorName,
    required int gen,
  }) async {
    disconnect();
    _roomCode = roomCode;
    _isRunner = isRunner;
    _guestName = guestName;

    final token = await _storage.read(key: 'auth_token');
    final isGuest = guestName != null;

    if (!isGuest && token == null) {
      throw Exception('No hay token de autenticación');
    }

    // Derivar la URL base del servidor a partir de ApiConfig.baseUrl
    // (ej. https://app-pasos-za8s.onrender.com/api -> https://app-pasos-za8s.onrender.com)
    final baseUrl = ApiConfig.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');

    final completer = Completer<void>();

    final optionBuilder = io_client.OptionBuilder()
        .setTransports(['websocket'])
        // Sin forceNew, socket_io_client reutiliza el Manager cacheado por
        // URL y puede conservar el query (roomCode/isRunner) de la sala
        // anterior al cambiar de carrera.
        .enableForceNew()
        // Reintentar para siempre: en una carrera larga con mala señal la
        // red puede caer muchas veces; antes se rendía tras 10 intentos.
        .setReconnectionAttempts(double.infinity)
        .setReconnectionDelay(1000)
        .setReconnectionDelayMax(5000)
        .disableAutoConnect()
        .setQuery({
          'roomCode': roomCode,
          'isRunner': isRunner.toString(),
          if (isGuest) 'guest': 'true',
          if (isGuest) 'guestName': guestName,
          // Espectador con cuenta: nombre elegido para el chat de la sala.
          if (!isGuest && !isRunner && spectatorName != null) 'spectatorName': spectatorName,
        });

    if (!isGuest && token != null) {
      optionBuilder.setAuth({'token': token});
    }

    _socket = io_client.io(baseUrl, optionBuilder.build());

    _socket!.onConnect((_) {
      // Ignorar eventos de un socket de una conexión ya reemplazada.
      if (gen != _connectGen) return;
      _isConnected = true;
      debugPrint('[WS] Conectado a $baseUrl (room: $roomCode, runner: $isRunner)');
      // También se dispara en cada reconexión automática.
      _eventsController.add({'type': 'connection', 'data': true});
      if (!completer.isCompleted) completer.complete();
    });

    _socket!.onDisconnect((reason) {
      if (gen != _connectGen) return;
      _isConnected = false;
      debugPrint('[WS] Desconectado (razón: $reason)');
      _eventsController.add({'type': 'connection', 'data': false});
    });

    _socket!.onConnectError((err) {
      if (gen != _connectGen) return;
      _isConnected = false;
      debugPrint('[WS] Error de conexión: $err');
      // Solo un rechazo del servidor (token inválido, etc.) es definitivo.
      // Un fallo de red en el primer intento es MUY común con datos móviles
      // (la radio sale de reposo, DNS lento, cambio de antena): antes se
      // abortaba aquí y la app decía "sin conexión" aunque hubiera datos.
      // Ahora se deja que la reconexión automática siga intentando hasta el
      // timeout de abajo.
      final isAuthError = '$err'.contains('Authentication error') || '$err'.contains('NAME_REQUIRED');
      if (isAuthError && !completer.isCompleted) {
        completer.completeError(Exception('Error de conexión: $err'));
      }
      // En reconexiones no se emite aviso por cada intento fallido: la UI
      // ya muestra el estado "Reconectando…" vía el evento 'connection'.
    });

    // Eventos del backend -> stream unificado. ('error' se registra solo
    // aquí: onError() escucha el mismo evento y duplicaba cada aviso.)
    for (final event in [
      'connected',
      'locationUpdate',
      'locationBatch',
      'routeUpdated',
      'trackingResumed',
      'chatMessage',
      'powerUp',
      'trackingStopped',
      'sosAlert',
      'sosResolved',
      'feedReaction',
      'userJoined',
      'userLeft',
      'error',
    ]) {
      _socket!.on(event, (data) {
        if (gen != _connectGen) return;
        _eventsController.add({'type': event, 'data': data});
      });
    }

    _socket!.connect();

    try {
      await completer.future.timeout(const Duration(seconds: 25));
      // Verificar estabilidad: si el socket se desconectó inmediatamente
      // después del handshake (problema común con redes móviles inestables
      // o proxies que cortan la conexión), esperar la reconexión automática.
      if (!_isConnected) {
        debugPrint('[WS] Conectado pero cayó inmediatamente, esperando reconexión...');
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          if (_isConnected) break;
        }
        if (!_isConnected) {
          debugPrint('[WS] No se pudo estabilizar la conexión tras 5s');
          throw Exception(
            'La conexión se cayó justo después de establecerse. '
            'Verifica tu señal de datos.',
          );
        }
      }
      debugPrint('[WS] Conexión estable');
    } catch (e) {
      // Solo marcar desconectado si esta llamada sigue siendo la vigente:
      // una conexión vieja que expira no debe pisar el estado de una nueva.
      if (gen == _connectGen) {
        _isConnected = false;
      }
      rethrow;
    }
  }

  bool sendChatMessage(String message) {
    if (!_isConnected || _socket == null) return false;
    _socket!.emit('chatMessage', {'message': message});
    return true;
  }

  /// Power-up / ánimo en vivo (solo espectadores). [text] solo para 'voz';
  /// [senderName] solo lo respeta el servidor para invitados.
  bool sendPowerUp(String type, {String? text, String? senderName}) {
    if (!_isConnected || _socket == null) return false;
    _socket!.emit('powerUp', {
      'type': type,
      if (text != null) 'text': text,
      if (senderName != null) 'senderName': senderName,
    });
    return true;
  }

  void sendStopTracking() {
    if (!_isConnected || _socket == null) return;
    _socket!.emit('stopTracking');
  }

  void disconnect() {
    _socket?.dispose();
    _socket = null;
    _isConnected = false;
  }

  Future<void> reconnect() async {
    final roomCode = _roomCode;
    if (roomCode == null || _isConnected) return;

    // Reuse the existing Socket.IO client when possible. Calling connect()
    // creates a new socket and emits disconnect on the old one, which can
    // trigger the backend's runner disconnect timeout.
    final socket = _socket;
    if (socket != null) {
      socket.connect();
      for (var attempt = 0; attempt < 40; attempt++) {
        if (_isConnected) return;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      throw Exception('Tiempo de espera agotado al reconectar');
    }

    await connect(
      roomCode: roomCode,
      isRunner: _isRunner,
      guestName: _guestName,
    );
  }
}
