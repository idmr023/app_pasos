import 'package:audioplayers/audioplayers.dart';

/// Pitidos de la app (fin de descanso, fin de cuenta atrás): bajan el volumen
/// de la música mientras suenan en vez de quitarle el foco de audio.
///
/// Por defecto `audioplayers` pide el foco permanente en Android
/// (`AUDIOFOCUS_GAIN`): Spotify/YouTube Music se pausaban con el pitido y no
/// volvían. Con `duckOthers` el foco es transitorio y la música sigue sola.
Future<void> useDucking(AudioPlayer player) async {
  try {
    await player.setAudioContext(
      AudioContextConfig(focus: AudioContextConfigFocus.duckOthers).build(),
    );
  } catch (_) {
    // Plataforma sin contexto de audio (web, escritorio, tests): el pitido suena igual.
  }
}
