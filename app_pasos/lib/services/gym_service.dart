import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api.dart';
import 'package:app_pasos/config/http_client.dart';

Map<String, dynamic> _parseJson(http.Response response) {
  try {
    final data = jsonDecode(response.body);
    if (data is Map<String, dynamic>) return data;
  } catch (_) {}
  throw Exception('El servidor no respondió correctamente. Verifica tu conexión.');
}

class GymService {
  final String token;

  GymService(this.token);

  Future<Map<String, dynamic>> getExercises({String? category, String? search, int limit = 20, int offset = 0}) async {
    final queryParams = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
    };
    if (category != null) queryParams['category'] = category;
    if (search != null && search.isNotEmpty) queryParams['search'] = search;
    if (category == null) queryParams['excludeWarmup'] = 'true';

    final uri = Uri.parse('${ApiConfig.baseUrl}/gym/exercises')
        .replace(queryParameters: queryParams.isNotEmpty ? queryParams : null);

    final response = await apiHttp.get(uri, headers: {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    }).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener ejercicios');
    }
    return data;
  }

  Future<Map<String, dynamic>> getRoutines({bool? isWarmup}) async {
    final queryParams = <String, String>{};
    if (isWarmup != null) queryParams['isWarmup'] = isWarmup.toString();

    final uri = Uri.parse('${ApiConfig.baseUrl}/gym/routines')
        .replace(queryParameters: queryParams.isNotEmpty ? queryParams : null);

    final response = await apiHttp.get(uri, headers: {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    }).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener rutinas');
    }
    return data;
  }

  Future<Map<String, dynamic>> getExercise(String id) async {
    final response = await apiHttp.get(
      Uri.parse('${ApiConfig.baseUrl}/gym/exercises/${Uri.encodeComponent(id)}'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener ejercicio');
    }
    return data;
  }

  Future<Map<String, dynamic>> getRoutine(String id) async {
    final response = await apiHttp.get(
      Uri.parse('${ApiConfig.baseUrl}/gym/routines/$id'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener rutina');
    }
    return data;
  }

  Future<Map<String, dynamic>> createRoutine(Map<String, dynamic> body) async {
    final response = await apiHttp.post(
      Uri.parse('${ApiConfig.baseUrl}/gym/routines'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 201) {
      throw Exception(data['error'] ?? 'Error al crear rutina');
    }
    return data;
  }

  Future<Map<String, dynamic>> updateRoutine(String id, Map<String, dynamic> body) async {
    final response = await apiHttp.put(
      Uri.parse('${ApiConfig.baseUrl}/gym/routines/$id'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al actualizar rutina');
    }
    return data;
  }

  Future<void> deleteRoutine(String id) async {
    final response = await apiHttp.delete(
      Uri.parse('${ApiConfig.baseUrl}/gym/routines/$id'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(ApiConfig.timeout);

    if (response.statusCode != 200) {
      final data = _parseJson(response);
      throw Exception(data['error'] ?? 'Error al eliminar rutina');
    }
  }

  Future<Map<String, dynamic>> logWorkout(Map<String, dynamic> body) async {
    final response = await apiHttp.post(
      Uri.parse('${ApiConfig.baseUrl}/gym/workouts'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 201) {
      throw Exception(data['error'] ?? 'Error al registrar entrenamiento');
    }
    return data;
  }

  Future<Map<String, dynamic>> getStreak() async {
    final response = await apiHttp.get(
      Uri.parse('${ApiConfig.baseUrl}/gym/streak'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener racha');
    }
    return data;
  }

  Future<Map<String, dynamic>> getPersonalRecords() async {
    final response = await apiHttp.get(
      Uri.parse('${ApiConfig.baseUrl}/gym/personal-records'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener marcas personales');
    }
    return data;
  }

  Future<Map<String, dynamic>> setPersonalRecord(String exerciseId, double weightKg, {String exerciseName = ''}) async {
    final response = await apiHttp.post(
      Uri.parse('${ApiConfig.baseUrl}/gym/personal-record'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'exerciseId': exerciseId,
        'weightKg': weightKg,
        'exerciseName': exerciseName,
      }),
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al guardar marca personal');
    }
    return data;
  }

  Future<Map<String, dynamic>> getProgress(List<String> exerciseIds) async {
    final ids = Uri.encodeQueryComponent(exerciseIds.join(','));
    final response = await apiHttp.get(
      Uri.parse('${ApiConfig.baseUrl}/gym/progress?exerciseIds=$ids'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener progresión');
    }
    return data;
  }

  Future<Map<String, dynamic>> updateProgress(String exerciseId, Map<String, dynamic> body) async {
    final response = await apiHttp.put(
      Uri.parse('${ApiConfig.baseUrl}/gym/progress/${Uri.encodeComponent(exerciseId)}'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al actualizar progresión');
    }
    return data;
  }

  Future<Map<String, dynamic>> getWeightAchievements() async {
    final response = await apiHttp.get(
      Uri.parse('${ApiConfig.baseUrl}/gym/weight-achievements'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener logros de peso');
    }
    return data;
  }

  Future<Map<String, dynamic>> getXpWeightRewards() async {
    final response = await apiHttp.get(
      Uri.parse('${ApiConfig.baseUrl}/xp/weight-rewards'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener logros de peso');
    }
    return data;
  }

  Future<Map<String, dynamic>> getQuote(int weeks) async {
    final response = await apiHttp.get(
      Uri.parse('${ApiConfig.baseUrl}/gym/quote?weeks=$weeks'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(ApiConfig.timeout);

    final data = _parseJson(response);
    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Error al obtener frase');
    }
    return data;
  }
}
