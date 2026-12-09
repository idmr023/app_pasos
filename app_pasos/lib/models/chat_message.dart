/// Entrada de la base de conocimiento usada para responder (RAG).
class ChatSource {
  final String id;
  final String title;
  final String? category;

  const ChatSource({required this.id, required this.title, this.category});

  factory ChatSource.fromJson(Map<String, dynamic> json) => ChatSource(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        category: json['category']?.toString(),
      );
}

class ChatMessage {
  final String role;
  final String content;
  final DateTime timestamp;

  /// Solo respuestas del Coach: 'ai' (IA + base de conocimiento) o 'kb'
  /// (base de conocimiento, sin IA). null en mensajes antiguos.
  final String? mode;
  final List<ChatSource> sources;

  ChatMessage({
    required this.role,
    required this.content,
    DateTime? timestamp,
    this.mode,
    this.sources = const [],
  }) : timestamp = timestamp ?? DateTime.now();

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      role: json['role'] as String,
      content: json['content'] as String,
      timestamp: json['timestamp'] != null
          ? DateTime.parse(json['timestamp'] as String)
          : DateTime.now(),
      mode: json['mode'] as String?,
      sources: (json['sources'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => ChatSource.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'role': role,
        'content': content,
        'timestamp': timestamp.toIso8601String(),
        if (mode != null) 'mode': mode,
      };

  bool get isUser => role == 'user';
  bool get isAssistant => role == 'assistant';
  bool get fromKnowledgeBase => mode == 'kb';

  /// Mensaje del avatar de Inicio ("¿cómo te fue?") guardado en el chat.
  bool get fromCompanion => mode == 'coach';
}
