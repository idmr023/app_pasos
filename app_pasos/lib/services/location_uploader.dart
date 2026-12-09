import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config/api.dart';
import '../config/http_client.dart';

/// Envía los puntos GPS del corredor al backend por HTTP
/// (`POST /tracking/:roomCode/locations`).
///
/// Por qué HTTP y no el socket: con datos móviles en movimiento la conexión
/// abierta se cae a cada rato (cambio de antena, de IP, ahorro de batería),
/// mientras que una petición corta que se reintenta sola casi siempre pasa.
/// El socket queda solo para recibir chat y ánimos.
///
/// La cola se guarda en disco: si Android cierra la app a mitad de carrera
/// los puntos no se pierden y se suben la próxima vez que se abra la app
/// ([drainOrphans]).
class LocationUploader {
  LocationUploader({
    http.Client? client,
    Future<Directory?> Function()? queueDir,
    Future<String?> Function()? readToken,
    Duration interval = const Duration(seconds: 5),
  })  : _client = client ?? apiHttp,
        _queueDirProvider = queueDir ?? _defaultQueueDir,
        _readToken = readToken ?? _defaultReadToken,
        _interval = interval;

  static final LocationUploader instance = LocationUploader();

  static const int maxPending = 7200; // ~6 h a 1 punto cada 3 s
  static const int batchSize = 200;
  static const Duration _requestTimeout = Duration(seconds: 15);
  static const Duration _maxBackoff = Duration(seconds: 15);
  static const Duration _orphanMaxAge = Duration(days: 3);

  final http.Client _client;
  final Future<Directory?> Function() _queueDirProvider;
  final Future<String?> Function() _readToken;
  final Duration _interval;

  String? _roomCode;
  final List<Map<String, dynamic>> _pending = [];
  Timer? _timer;
  Timer? _persistTimer;
  bool _uploading = false;
  int _failures = 0;
  DateTime? _nextAttemptAt;
  bool _drainingOrphans = false;

  /// Cantidad de puntos aún no confirmados por el servidor.
  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);

  /// true si la última subida falló por red (para el aviso "Señal débil").
  final ValueNotifier<bool> lastUploadFailed = ValueNotifier<bool>(false);

  String? get roomCode => _roomCode;
  int get pending => _pending.length;

  // ---------------------------------------------------------------- carrera

  /// Empieza a subir los puntos de [roomCode]. Si había una cola guardada de
  /// esa misma sala (la app se cerró), se recupera.
  Future<void> start(String roomCode) async {
    if (_roomCode != null && _roomCode != roomCode) await stop();
    _roomCode = roomCode;
    _failures = 0;
    _nextAttemptAt = null;
    lastUploadFailed.value = false;
    final saved = await _readQueueFile(roomCode);
    if (saved.isNotEmpty) {
      final known = _pending.map((p) => p['timestamp']).toSet();
      _pending.insertAll(0, saved.where((p) => !known.contains(p['timestamp'])));
    }
    _notifyPending();
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) => _tick());
  }

  void add(Map<String, dynamic> point) {
    if (_roomCode == null) return;
    _pending.add(point);
    if (_pending.length > maxPending) _thin();
    _notifyPending();
    _schedulePersist();
  }

  /// Intenta subir todo antes de cerrar la carrera. true si no quedó nada.
  Future<bool> flush({Duration timeout = const Duration(seconds: 20)}) async {
    final deadline = DateTime.now().add(timeout);
    _nextAttemptAt = null; // ignorar el backoff: el usuario está esperando
    while (_pending.isNotEmpty && DateTime.now().isBefore(deadline)) {
      final ok = await _uploadOnce();
      if (_pending.isEmpty) break;
      if (!ok) await Future<void>.delayed(const Duration(seconds: 1));
    }
    return _pending.isEmpty;
  }

  /// Detiene la carrera actual. Lo que no se pudo subir queda en disco y
  /// se envía después con [drainOrphans].
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _persistTimer?.cancel();
    _persistTimer = null;
    // Primero se limpia el estado (síncrono) y luego se escribe la copia: si
    // otra carrera llama a start() mientras se escribe, no se la pisa.
    final room = _roomCode;
    final leftover = List<Map<String, dynamic>>.of(_pending);
    _roomCode = null;
    _pending.clear();
    _failures = 0;
    _nextAttemptAt = null;
    lastUploadFailed.value = false;
    _notifyPending();
    if (room != null) await _writeQueueFile(room, leftover);
  }

  Future<void> _tick() async {
    final next = _nextAttemptAt;
    if (next != null && DateTime.now().isBefore(next)) return;
    await _uploadOnce();
  }

  /// Sube un lote. Devuelve true si el servidor lo confirmó (o no había nada).
  Future<bool> _uploadOnce() async {
    final room = _roomCode;
    if (_uploading || room == null || _pending.isEmpty) return true;
    _uploading = true;
    try {
      final batch = _pending.take(batchSize).toList();
      final result = await _post(room, batch);
      if (_roomCode != room) return false; // la carrera cambió mientras tanto
      switch (result) {
        case _UploadResult.ok:
          _removeUploaded(batch);
          _failures = 0;
          _nextAttemptAt = null;
          lastUploadFailed.value = false;
          _notifyPending();
          await _writeQueueFile(room, _pending);
          return true;
        case _UploadResult.drop:
          // La sala no existe o no es nuestra: reintentar no sirve.
          _pending.clear();
          _notifyPending();
          await _writeQueueFile(room, _pending);
          return true;
        case _UploadResult.retry:
          _failures++;
          final secs = (_interval.inSeconds * (1 << (_failures - 1).clamp(0, 4)))
              .clamp(1, _maxBackoff.inSeconds);
          _nextAttemptAt = DateTime.now().add(Duration(seconds: secs));
          lastUploadFailed.value = true;
          return false;
      }
    } finally {
      _uploading = false;
    }
  }

  void _removeUploaded(List<Map<String, dynamic>> batch) {
    // El lote es el inicio de la cola salvo que _thin() la haya tocado
    // mientras tanto (no toca los primeros batchSize), así que basta con
    // quitar por identidad desde el principio.
    final sent = batch.toSet();
    _pending.removeWhere(sent.contains);
  }

  /// Se descarta uno de cada dos puntos de la mitad más antigua (sin tocar
  /// el lote que puede estar en vuelo): se pierde resolución del mapa, no
  /// distancia, porque cada punto lleva la distancia acumulada.
  void _thin() {
    const from = batchSize;
    final half = _pending.length ~/ 2;
    if (half <= from) return;
    final thinned = <Map<String, dynamic>>[];
    for (var i = from; i < half; i += 2) {
      thinned.add(_pending[i]);
    }
    _pending.replaceRange(from, half, thinned);
  }

  void _notifyPending() => pendingCount.value = _pending.length;

  void _schedulePersist() {
    if (_persistTimer?.isActive ?? false) return;
    _persistTimer = Timer(const Duration(seconds: 3), () {
      final room = _roomCode;
      if (room != null) _writeQueueFile(room, _pending);
    });
  }

  // ---------------------------------------------------------------- red

  Future<_UploadResult> _post(String room, List<Map<String, dynamic>> batch) async {
    final token = await _readToken();
    if (token == null) return _UploadResult.retry;
    try {
      final response = await _client
          .post(
            Uri.parse('${ApiConfig.baseUrl}/tracking/$room/locations'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'points': batch}),
          )
          .timeout(_requestTimeout);
      if (response.statusCode == 200) return _UploadResult.ok;
      if (response.statusCode == 404 || response.statusCode == 403) {
        return _UploadResult.drop;
      }
      debugPrint('[Uploader] HTTP ${response.statusCode}: ${response.body}');
      return _UploadResult.retry;
    } catch (e) {
      debugPrint('[Uploader] Sin red: $e');
      return _UploadResult.retry;
    }
  }

  // ---------------------------------------------------------------- huérfanos

  /// Sube colas que quedaron en disco de carreras anteriores (la app se
  /// cerró o no había red al terminar). Best-effort: si falla, se reintenta
  /// en la próxima apertura.
  Future<void> drainOrphans() async {
    if (_drainingOrphans) return;
    _drainingOrphans = true;
    try {
      final dir = await _queueDirProvider();
      if (dir == null || !await dir.exists()) return;
      final files = await dir
          .list()
          .where((e) => e is File && e.path.endsWith('.json'))
          .cast<File>()
          .toList();
      for (final file in files) {
        final room = _roomFromPath(file.path);
        if (room == null || room == _roomCode) continue;
        final stat = await file.stat();
        if (DateTime.now().difference(stat.modified) > _orphanMaxAge) {
          await _deleteQuietly(file);
          continue;
        }
        final points = await _readQueueFile(room);
        var remaining = points;
        while (remaining.isNotEmpty) {
          final batch = remaining.take(batchSize).toList();
          final result = await _post(room, batch);
          if (result == _UploadResult.retry) break;
          if (result == _UploadResult.drop) {
            remaining = const [];
            break;
          }
          remaining = remaining.skip(batch.length).toList();
        }
        if (room == _roomCode) continue; // empezó una carrera con esa sala
        await _writeQueueFile(room, remaining);
        if (remaining.isNotEmpty) break; // sin red: dejar el resto para luego
      }
    } catch (e) {
      debugPrint('[Uploader] Error subiendo colas pendientes: $e');
    } finally {
      _drainingOrphans = false;
    }
  }

  /// Colas pendientes de subir (vista "Pendientes de subir"): la de la
  /// carrera en curso (en memoria) + las que quedaron en disco.
  Future<List<PendingQueue>> listPendingQueues() async {
    final out = <PendingQueue>[];
    final active = _roomCode;
    if (active != null && _pending.isNotEmpty) {
      out.add(PendingQueue.fromPoints(active, _pending, isActive: true));
    }
    try {
      final dir = await _queueDirProvider();
      if (dir == null || !await dir.exists()) return out;
      final files = await dir
          .list()
          .where((e) => e is File && e.path.endsWith('.json'))
          .cast<File>()
          .toList();
      for (final file in files) {
        final room = _roomFromPath(file.path);
        if (room == null || room == active) continue;
        final points = await _readQueueFile(room);
        if (points.isEmpty) continue;
        out.add(PendingQueue.fromPoints(room, points));
      }
    } catch (e) {
      debugPrint('[Uploader] No se pudieron listar las colas: $e');
    }
    return out;
  }

  /// "Subir ahora": fuerza la cola activa y las huérfanas.
  Future<void> uploadAllNow() async {
    if (_roomCode != null) await flush(timeout: const Duration(seconds: 20));
    await drainOrphans();
  }

  /// Descarta la cola de una carrera (si el usuario ya no la quiere subir).
  Future<void> discardQueue(String room) async {
    if (room == _roomCode) return;
    final file = await _queueFile(room);
    if (file != null) await _deleteQuietly(file);
  }

  // ---------------------------------------------------------------- disco

  static Future<Directory?> _defaultQueueDir() async {
    if (kIsWeb) return null;
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/tracking_queue');
  }

  static Future<String?> _defaultReadToken() =>
      const FlutterSecureStorage().read(key: 'auth_token');

  static String? _roomFromPath(String path) {
    final name = path.split(Platform.pathSeparator).last.split('/').last;
    final match = RegExp(r'^([A-Z0-9]{1,12})\.json$').firstMatch(name);
    return match?.group(1);
  }

  Future<File?> _queueFile(String room) async {
    final dir = await _queueDirProvider();
    if (dir == null) return null;
    final safe = room.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (safe.isEmpty) return null;
    return File('${dir.path}/$safe.json');
  }

  Future<List<Map<String, dynamic>>> _readQueueFile(String room) async {
    try {
      final file = await _queueFile(room);
      if (file == null || !await file.exists()) return [];
      final data = jsonDecode(await file.readAsString());
      if (data is! Map || data['points'] is! List) return [];
      return (data['points'] as List)
          .whereType<Map>()
          .map((p) => Map<String, dynamic>.from(p))
          .toList();
    } catch (e) {
      debugPrint('[Uploader] Cola en disco ilegible ($room): $e');
      return [];
    }
  }

  Future<void> _writeQueueFile(String room, List<Map<String, dynamic>> points) async {
    try {
      final file = await _queueFile(room);
      if (file == null) return;
      if (points.isEmpty) {
        await _deleteQuietly(file);
        return;
      }
      await file.parent.create(recursive: true);
      // Escritura atómica: si la app muere a mitad, queda el archivo anterior.
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode({'roomCode': room, 'points': points}), flush: true);
      await tmp.rename(file.path);
    } catch (e) {
      debugPrint('[Uploader] No se pudo guardar la cola ($room): $e');
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

enum _UploadResult { ok, retry, drop }

/// Resumen de una cola de puntos GPS sin subir.
class PendingQueue {
  final String roomCode;
  final int count;
  final DateTime? oldest;
  final DateTime? newest;
  final bool isActive;

  const PendingQueue({
    required this.roomCode,
    required this.count,
    this.oldest,
    this.newest,
    this.isActive = false,
  });

  factory PendingQueue.fromPoints(
    String room,
    List<Map<String, dynamic>> points, {
    bool isActive = false,
  }) {
    DateTime? parse(dynamic v) {
      if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
      if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
      if (v is String) return DateTime.tryParse(v)?.toLocal();
      return null;
    }

    final times = points.map((p) => parse(p['timestamp'])).whereType<DateTime>().toList()
      ..sort();
    return PendingQueue(
      roomCode: room,
      count: points.length,
      oldest: times.isEmpty ? null : times.first,
      newest: times.isEmpty ? null : times.last,
      isActive: isActive,
    );
  }
}
