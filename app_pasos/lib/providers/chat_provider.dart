import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/chat_message.dart';
import '../services/chat_service.dart';

class ChatProvider extends ChangeNotifier {
  ChatService? _service;

  List<ChatMessage> _messages = [];
  bool _isLoading = false;
  String? _error;
  bool _initialized = false;

  /// "Modo sin IA": el Coach responde solo con la base de conocimiento,
  /// calculadoras y tus datos (instantáneo y sin gastar cuota de IA).
  bool _offlineMode = false;
  static const _offlinePrefKey = 'coach_offline_mode';

  /// Preguntas sugeridas tras la última respuesta (chips).
  List<String> _suggestions = defaultSuggestions;

  /// Aviso del servidor (p. ej. "la IA no está disponible ahora…").
  String? _notice;

  static const defaultSuggestions = [
    '¿Cuántos pasos llevo hoy?',
    '¿Cuál fue mi última carrera?',
    '¿Cuánto haría en 10K?',
    '¿A qué ritmo hago 5 km en 30 min?',
    '¿Qué como antes de correr?',
    '¿Cómo veo mi carrera en 3D?',
  ];

  List<ChatMessage> get messages => _messages;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get initialized => _initialized;
  bool get offlineMode => _offlineMode;
  List<String> get suggestions => _suggestions;
  String? get notice => _notice;

  void setToken(String token) {
    _service = ChatService(token);
  }

  Future<void> loadHistory() async {
    try {
      _offlineMode = (await SharedPreferences.getInstance()).getBool(_offlinePrefKey) ?? false;
    } catch (_) {}
    if (_service == null) return;
    try {
      _messages = await _service!.getHistory();
      _initialized = true;
      notifyListeners();
    } catch (_) {
      _initialized = true;
      notifyListeners();
    }
  }

  Future<void> setOfflineMode(bool value) async {
    _offlineMode = value;
    _notice = null;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setBool(_offlinePrefKey, value);
    } catch (_) {}
  }

  Future<void> sendMessage(String text) async {
    if (text.trim().isEmpty) return;
    if (_service == null) {
      _error =
          'La sesión no está lista. Vuelve a entrar a tu cuenta e inténtalo de nuevo.';
      notifyListeners();
      return;
    }

    final userMsg = ChatMessage(role: 'user', content: text.trim());
    _messages.add(userMsg);
    _isLoading = true;
    _error = null;
    _notice = null;
    notifyListeners();

    try {
      final data = await _service!.sendMessage(text.trim(), offline: _offlineMode);
      final replyText = data['reply'];
      if (replyText is! String || replyText.trim().isEmpty) {
        throw Exception('El servidor no devolvió una respuesta válida.');
      }
      final reply = ChatMessage(
        role: 'assistant',
        content: replyText,
        mode: data['mode'] as String?,
        sources: (data['sources'] as List? ?? const [])
            .whereType<Map>()
            .map((m) => ChatSource.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
      );
      _messages.add(reply);
      final sug = (data['suggestions'] as List? ?? const []).whereType<String>().toList();
      _suggestions = sug.isNotEmpty ? sug : defaultSuggestions;
      _notice = data['notice'] as String?;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> clearConversation() async {
    if (_service == null) return;
    try {
      await _service!.clearHistory();
      _messages = [];
      _error = null;
      _notice = null;
      _suggestions = defaultSuggestions;
      notifyListeners();
    } catch (_) {}
  }
}
