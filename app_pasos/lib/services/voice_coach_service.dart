import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Reconocimiento de voz para el Coach durante la carrera. Si el celular no
/// tiene reconocimiento (o no hay permiso), [listenOnce] devuelve null y la
/// UI lee el resumen completo.
class VoiceCoachService {
  VoiceCoachService._();
  static final VoiceCoachService instance = VoiceCoachService._();

  final SpeechToText _stt = SpeechToText();
  bool? _available;

  Future<bool> _ensure() async {
    if (_available != null) return _available!;
    try {
      _available = await _stt.initialize(onError: (e) => debugPrint('[Voz] $e'));
    } catch (e) {
      debugPrint('[Voz] No disponible: $e');
      _available = false;
    }
    return _available!;
  }

  /// Escucha una frase (máx. 6 s) y devuelve el texto, o null.
  Future<String?> listenOnce() async {
    if (kIsWeb || !await _ensure()) return null;
    String? result;
    var done = false;
    await _stt.listen(
      onResult: (r) {
        result = r.recognizedWords;
        if (r.finalResult) done = true;
      },
      listenOptions: SpeechListenOptions(
        partialResults: false,
        cancelOnError: true,
        listenFor: const Duration(seconds: 6),
        pauseFor: const Duration(seconds: 2),
        localeId: 'es_PE',
      ),
    );
    final until = DateTime.now().add(const Duration(seconds: 8));
    while (!done && _stt.isListening && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (_stt.isListening) await _stt.stop();
    return (result?.trim().isEmpty ?? true) ? null : result;
  }

  Future<void> cancel() async {
    if (_stt.isListening) await _stt.cancel();
  }
}
