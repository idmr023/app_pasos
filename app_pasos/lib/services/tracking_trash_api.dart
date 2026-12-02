import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:app_pasos/config/api.dart';
import 'package:app_pasos/config/http_client.dart';

/// Papelera de recorridos grabados: eliminar, restaurar y borrar definitivo.
/// El backend guarda lo eliminado 15 días y luego lo purga con sus puntos GPS.
class TrackingTrashApi {
  static const _storage = FlutterSecureStorage();

  static Future<Map<String, String>> _headers() async {
    final token = await _storage.read(key: 'auth_token');
    if (token == null) throw Exception('Sesión no válida');
    return {'Authorization': 'Bearer $token'};
  }

  static Uri _uri(String path) =>
      Uri.parse('${ApiConfig.baseUrl}/tracking/sessions$path');

  static Never _fail(int status, String body) {
    String msg = '';
    try {
      msg = (json.decode(body)['error'] ?? '').toString();
    } catch (_) {}
    throw Exception(msg.isNotEmpty ? msg : 'Error del servidor ($status)');
  }

  /// Mueve la carrera a la papelera.
  static Future<void> moveToTrash(String code) async {
    final r = await apiHttp
        .delete(_uri('/$code'), headers: await _headers())
        .timeout(ApiConfig.timeout);
    if (r.statusCode != 200) _fail(r.statusCode, r.body);
  }

  static Future<void> restore(String code) async {
    final r = await apiHttp
        .post(_uri('/$code/restore'), headers: await _headers())
        .timeout(ApiConfig.timeout);
    if (r.statusCode != 200) _fail(r.statusCode, r.body);
  }

  static Future<void> deleteForever(String code) async {
    final r = await apiHttp
        .delete(_uri('/$code/permanent'), headers: await _headers())
        .timeout(ApiConfig.timeout);
    if (r.statusCode != 200) _fail(r.statusCode, r.body);
  }

  static Future<void> emptyTrash() async {
    final r = await apiHttp
        .delete(_uri('/trash'), headers: await _headers())
        .timeout(ApiConfig.timeout);
    if (r.statusCode != 200) _fail(r.statusCode, r.body);
  }

  /// Carreras en la papelera (cada una con `daysLeft` y `purgeAt`).
  static Future<List<Map<String, dynamic>>> list() async {
    final r = await apiHttp
        .get(_uri('/trash'), headers: await _headers())
        .timeout(ApiConfig.timeout);
    if (r.statusCode != 200) _fail(r.statusCode, r.body);
    final sessions = json.decode(r.body)['sessions'];
    if (sessions is! List) return [];
    return sessions.map((s) => Map<String, dynamic>.from(s as Map)).toList();
  }
}
