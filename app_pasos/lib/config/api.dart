import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;

class ApiConfig {
  static String get baseUrl {
    const defined = String.fromEnvironment('BACKEND_URL');
    if (defined.isNotEmpty) return defined;
    if (kIsWeb) return 'https://app-pasos-za8s.onrender.com/api';
    if (Platform.isAndroid) return 'https://app-pasos-za8s.onrender.com/api';
    return 'http://localhost:3000/api';
  }

  static const Duration timeout = Duration(seconds: 60);

  /// Web pública (Sprint 10, docs/PUBLIC_WEB.md): inicio, ayuda y privacidad.
  /// `--dart-define=WEB_URL=https://…/`; en la app web, el mismo sitio (la app
  /// vive en /app/). null = no hay web todavía: no se muestran los enlaces.
  static String? get webUrl {
    const defined = String.fromEnvironment('WEB_URL');
    if (defined.isNotEmpty) return defined.endsWith('/') ? defined : '$defined/';
    if (kIsWeb) return '${Uri.base.origin}/';
    return null;
  }
}
