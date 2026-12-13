import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config/api.dart';
import '../config/http_client.dart';

/// Error HTTP con el cuerpo JSON (p. ej. 409 GPX_DUPLICATE trae `sessionId`).
/// `toString` mantiene el formato de `Exception` para que `rfError` lo limpie.
class RfApiException implements Exception {
  final int status;
  final String message;
  final Map<String, dynamic> data;
  RfApiException(this.status, this.message, this.data);

  String? get code => data['code']?.toString();

  @override
  String toString() => 'Exception: $message';
}

/// Cliente de las funciones de corredor: récords, dashboard, feed, zapatillas,
/// segmentos, plan, clubes y SOS (ver docs/RUN_FEATURES.md). Devuelve el JSON
/// tal cual: las pantallas leen los campos que necesitan.
class RunFeaturesApi {
  RunFeaturesApi._();
  static final RunFeaturesApi instance = RunFeaturesApi._();

  static const _storage = FlutterSecureStorage();

  /// Desfase local en minutos (Lima = -300) para agrupar por día/semana local.
  static int get tzOffsetMin => DateTime.now().timeZoneOffset.inMinutes;

  Future<Map<String, String>> _headers() async {
    final token = await _storage.read(key: 'auth_token');
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Uri _uri(String path, [Map<String, String>? q]) =>
      Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: q);

  Map<String, dynamic> _parse(http.Response res) {
    Map<String, dynamic>? data;
    try {
      final d = jsonDecode(res.body);
      if (d is Map<String, dynamic>) data = d;
    } catch (_) {}
    if (data == null) throw Exception('El servidor no respondió correctamente.');
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw RfApiException(res.statusCode, data['error']?.toString() ?? 'Error ${res.statusCode}', data);
    }
    return data;
  }

  Future<Map<String, dynamic>> get(String path, [Map<String, String>? q]) async {
    final res = await apiHttp.get(_uri(path, q), headers: await _headers()).timeout(ApiConfig.timeout);
    return _parse(res);
  }

  Future<Map<String, dynamic>> post(String path, [Object? body]) async {
    final res = await apiHttp
        .post(_uri(path), headers: await _headers(), body: jsonEncode(body ?? {}))
        .timeout(ApiConfig.timeout);
    return _parse(res);
  }

  Future<Map<String, dynamic>> put(String path, Object body) async {
    final res = await apiHttp
        .put(_uri(path), headers: await _headers(), body: jsonEncode(body))
        .timeout(ApiConfig.timeout);
    return _parse(res);
  }

  Future<Map<String, dynamic>> patch(String path, Object body) async {
    final res = await apiHttp
        .patch(_uri(path), headers: await _headers(), body: jsonEncode(body))
        .timeout(ApiConfig.timeout);
    return _parse(res);
  }

  Future<Map<String, dynamic>> delete(String path) async {
    final res = await apiHttp.delete(_uri(path), headers: await _headers()).timeout(ApiConfig.timeout);
    return _parse(res);
  }

  // ---- atajos
  Future<Map<String, dynamic>> stats() => get('/runs/stats', {'tz': '$tzOffsetMin', 'weeks': '12'});
  Future<Map<String, dynamic>> records() => get('/runs/records');
  Future<Map<String, dynamic>> feed() => get('/runs/feed');
  Future<Map<String, dynamic>> react(String code, String type) => post('/runs/$code/react', {'type': type});
  Future<Map<String, dynamic>> plan() => get('/plan', {'tz': '$tzOffsetMin'});
  Future<Map<String, dynamic>> shoes() => get('/shoes');
  Future<Map<String, dynamic>> clubs() => get('/clubs', {'tz': '$tzOffsetMin'});
  Future<Map<String, dynamic>> club(String id) => get('/clubs/$id', {'tz': '$tzOffsetMin'});
  Future<Map<String, dynamic>> clubMembers(String id) => get('/clubs/$id/members');
  Future<Map<String, dynamic>> setClubAdmin(String id, String userId, bool admin) =>
      put('/clubs/$id/admins/$userId', {'admin': admin});

  // Salidas grupales del club (ver docs/PANEL.md, fase 1).
  Future<Map<String, dynamic>> clubOutings(String id, {bool past = false}) =>
      get('/clubs/$id/outings', past ? {'past': 'true'} : null);
  Future<Map<String, dynamic>> clubOuting(String id, String oid) => get('/clubs/$id/outings/$oid');
  Future<Map<String, dynamic>> createOuting(String id, Map<String, dynamic> body) => post('/clubs/$id/outings', body);
  Future<Map<String, dynamic>> updateOuting(String id, String oid, Map<String, dynamic> body) =>
      put('/clubs/$id/outings/$oid', body);
  Future<Map<String, dynamic>> cancelOuting(String id, String oid) => delete('/clubs/$id/outings/$oid');
  Future<Map<String, dynamic>> outingRsvp(String id, String oid, {required bool going, String? paceGroup}) =>
      post('/clubs/$id/outings/$oid/rsvp', {'going': going, if (paceGroup != null) 'paceGroup': paceGroup});
  Future<Map<String, dynamic>> outingCheckin(String id, String oid, {double? lat, double? lng}) =>
      post('/clubs/$id/outings/$oid/checkin', {if (lat != null) 'lat': lat, if (lng != null) 'lng': lng});
  Future<Map<String, dynamic>> outingMark(String id, String oid, String userId, bool present) =>
      post('/clubs/$id/outings/$oid/checkin', {'userId': userId, 'present': present});
  Future<Map<String, dynamic>> clubSeries(String id) => get('/clubs/$id/series');
  Future<Map<String, dynamic>> stopSeries(String id, String sid) => delete('/clubs/$id/series/$sid');
  Future<Map<String, dynamic>> clubAttendance(String id, {int weeks = 8}) =>
      get('/clubs/$id/attendance', {'weeks': '$weeks'});
  // Eventos con inscripción pública (ver docs/PANEL.md, fase 2).
  Future<Map<String, dynamic>> clubEvents(String id) => get('/clubs/$id/events');
  Future<Map<String, dynamic>> clubEvent(String id, String eid) => get('/clubs/$id/events/$eid');
  Future<Map<String, dynamic>> createEvent(String id, Map<String, dynamic> body) => post('/clubs/$id/events', body);
  Future<Map<String, dynamic>> updateEvent(String id, String eid, Map<String, dynamic> body) =>
      put('/clubs/$id/events/$eid', body);
  Future<Map<String, dynamic>> cancelEvent(String id, String eid) => delete('/clubs/$id/events/$eid');
  Future<Map<String, dynamic>> eventRegistrations(String id, String eid, {String? status, String? q}) =>
      get('/clubs/$id/events/$eid/registrations', {
        if (status != null && status.isNotEmpty) 'status': status,
        if (q != null && q.isNotEmpty) 'q': q,
      });
  Future<Map<String, dynamic>> updateRegistration(String id, String eid, String rid, Map<String, dynamic> body) =>
      patch('/clubs/$id/events/$eid/registrations/$rid', body);
  Future<Map<String, dynamic>> registrationProof(String id, String eid, String rid) =>
      get('/clubs/$id/events/$eid/registrations/$rid/proof');
  Future<Map<String, dynamic>> assignBibs(String id, String eid) => post('/clubs/$id/events/$eid/bibs');
  Future<Map<String, dynamic>> exportRegistrations(String id, String eid) => get('/clubs/$id/events/$eid/export');
  Future<Map<String, dynamic>> eventCheckin(String id, String eid, String codeOrBib, {bool undo = false}) =>
      post('/clubs/$id/events/$eid/checkin', eventCheckinBody(codeOrBib, undo: undo));

  // Tracking avanzado (ver docs/PANEL.md, fase 3).
  Future<Map<String, dynamic>> clubLive(String id, {String? since, Iterable<String> known = const []}) =>
      get('/clubs/$id/live', {if (since != null) 'since': since, if (known.isNotEmpty) 'known': known.join(',')});
  Future<Map<String, dynamic>> clubDashboard(String id, {int weeks = 12}) =>
      get('/clubs/$id/dashboard', {'weeks': '$weeks', 'tz': '$tzOffsetMin'});
  Future<Map<String, dynamic>> compareRuns(List<String> codes) => get('/runs/compare', {'codes': codes.join(',')});
  Future<Map<String, dynamic>> mySessions({int limit = 50}) => get('/tracking/sessions', {'limit': '$limit'});

  Future<Map<String, dynamic>> contacts() => get('/safety/contacts');
}

/// Check-in de evento: solo dígitos (hasta 6) es un dorsal; lo demás, el
/// código de 8 caracteres o el enlace completo que trae el QR.
Map<String, dynamic> eventCheckinBody(String codeOrBib, {bool undo = false}) {
  final v = codeOrBib.trim();
  final isBib = RegExp(r'^\d{1,6}$').hasMatch(v);
  return {
    if (isBib) 'bib': int.parse(v) else 'code': v,
    if (undo) 'undo': true,
  };
}
