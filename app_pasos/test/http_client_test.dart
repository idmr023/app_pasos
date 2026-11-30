import 'package:app_pasos/config/http_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('reintenta una vez un GET si la conexión reutilizada estaba cerrada', () async {
    var calls = 0;
    final client = retryingClientForTest(MockClient((req) async {
      calls++;
      if (calls == 1) throw http.ClientException('Connection closed before full header was received');
      return http.Response('{"ok":true}', 200);
    }));
    final res = await client.get(Uri.parse('https://example.test/api/health'), headers: {'Authorization': 'Bearer x'});
    expect(res.statusCode, 200);
    expect(calls, 2);
  });

  test('no reintenta POST (no duplicar acciones)', () async {
    var calls = 0;
    final client = retryingClientForTest(MockClient((req) async {
      calls++;
      throw http.ClientException('fallo');
    }));
    await expectLater(
      client.post(Uri.parse('https://example.test/api/steps'), body: '{}'),
      throwsA(isA<http.ClientException>()),
    );
    expect(calls, 1);
  });

  test('el GET reintentado conserva método, headers y URL', () async {
    final seen = <http.BaseRequest>[];
    var calls = 0;
    final client = retryingClientForTest(MockClient((req) async {
      seen.add(req);
      if (++calls == 1) throw http.ClientException('x');
      return http.Response('ok', 200);
    }));
    await client.get(Uri.parse('https://example.test/a?b=1'), headers: {'Authorization': 'Bearer t'});
    expect(seen[1].url.toString(), 'https://example.test/a?b=1');
    expect(seen[1].headers['Authorization'], 'Bearer t');
    expect(seen[1].method, 'GET');
  });
}
