import 'dart:convert';
import 'dart:io';

import 'package:app_pasos/services/location_uploader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> pt(int ts) => {
      'latitude': -12.1,
      'longitude': -77.03,
      'distance': ts / 1000,
      'timestamp': ts,
    };

void main() {
  late Directory dir;
  late List<List<int>> received; // timestamps por request
  late bool online;

  LocationUploader build() {
    final client = MockClient((req) async {
      if (!online) throw const SocketException('sin red');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      received.add((body['points'] as List).map((p) => p['timestamp'] as int).toList());
      expect(req.url.path, endsWith('/tracking/ROOM01/locations'));
      expect(req.headers['Authorization'], 'Bearer tok');
      return http.Response('{"ok":true}', 200);
    });
    return LocationUploader(
      client: client,
      queueDir: () async => dir,
      readToken: () async => 'tok',
      interval: const Duration(hours: 1), // las pruebas suben con flush()
    );
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('uploader_test');
    received = [];
    online = true;
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('sube los puntos en lotes y vacía la cola', () async {
    final up = build();
    await up.start('ROOM01');
    for (var i = 1; i <= 250; i++) {
      up.add(pt(i));
    }
    expect(await up.flush(), isTrue);
    expect(received.map((b) => b.length).toList(), [200, 50]);
    expect(up.pending, 0);
    await up.stop();
    expect(File('${dir.path}/ROOM01.json').existsSync(), isFalse);
  });

  test('sin red conserva la cola en disco y la recupera al reabrir la app', () async {
    online = false;
    final first = build();
    await first.start('ROOM01');
    first
      ..add(pt(1))
      ..add(pt(2));
    expect(await first.flush(timeout: const Duration(milliseconds: 50)), isFalse);
    expect(first.lastUploadFailed.value, isTrue);
    await first.stop(); // simula cerrar la carrera / la app

    final file = File('${dir.path}/ROOM01.json');
    expect(file.existsSync(), isTrue);

    // "Nueva apertura de la app": otra instancia sube lo guardado.
    online = true;
    final second = build();
    await second.drainOrphans();
    expect(received, [
      [1, 2],
    ]);
    expect(file.existsSync(), isFalse);
  });

  test('al reanudar la misma sala recupera la cola guardada sin duplicar', () async {
    online = false;
    final first = build();
    await first.start('ROOM01');
    first.add(pt(10));
    await first.stop();

    online = true;
    final second = build();
    await second.start('ROOM01');
    second.add(pt(11));
    expect(second.pending, 2);
    expect(await second.flush(), isTrue);
    expect(received, [
      [10, 11],
    ]);
  });

  test('404/403 descartan la cola (sala inexistente)', () async {
    final up = LocationUploader(
      client: MockClient((_) async => http.Response('{"error":"x"}', 404)),
      queueDir: () async => dir,
      readToken: () async => 'tok',
      interval: const Duration(hours: 1),
    );
    await up.start('ROOM01');
    up.add(pt(1));
    expect(await up.flush(), isTrue);
    expect(up.pending, 0);
  });

  test('con la cola llena raleo la parte antigua sin tocar el lote en vuelo', () async {
    online = false;
    final up = build();
    await up.start('ROOM01');
    for (var i = 1; i <= LocationUploader.maxPending + 1; i++) {
      up.add(pt(i));
    }
    expect(up.pending, lessThan(LocationUploader.maxPending));
    await up.stop();
  });

  test('lista colas pendientes en disco y "subir ahora" las vacía', () async {
    online = false;
    final up = build();
    await up.start('ROOM01');
    for (var i = 1; i <= 30; i++) {
      up.add(pt(1700000000000 + i * 1000));
    }
    await up.flush(timeout: const Duration(milliseconds: 200));
    await up.stop(); // queda en disco como huérfana

    final queues = await up.listPendingQueues();
    expect(queues.length, 1);
    expect(queues.first.roomCode, 'ROOM01');
    expect(queues.first.count, 30);
    expect(queues.first.oldest!.isBefore(queues.first.newest!), isTrue);

    online = true;
    await up.uploadAllNow();
    expect(await up.listPendingQueues(), isEmpty);
  });
}
