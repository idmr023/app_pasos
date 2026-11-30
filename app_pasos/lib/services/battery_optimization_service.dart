import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Acceso al canal nativo `app_pasos/battery` (ver `MainActivity.kt`).
/// Fuera de Android todo responde "no hace falta".
class BatteryOptimizationService {
  static const MethodChannel _channel = MethodChannel('app_pasos/battery');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// true si la app ya está fuera del ahorro de batería (o no aplica).
  static Future<bool> isIgnoringOptimizations() async {
    if (!isSupported) return true;
    try {
      return await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ?? true;
    } on PlatformException catch (e) {
      debugPrint('[Battery] $e');
      return true;
    } on MissingPluginException {
      return true;
    }
  }

  /// Abre el diálogo del sistema para permitir que la app no se optimice.
  static Future<bool> requestIgnoreOptimizations() async {
    if (!isSupported) return true;
    try {
      return await _channel.invokeMethod<bool>('requestIgnoreBatteryOptimizations') ?? false;
    } on PlatformException catch (e) {
      debugPrint('[Battery] $e');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Ajustes de la app (para opciones del fabricante como "Inicio automático").
  static Future<bool> openAppSettings() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('openAppSettings') ?? false;
    } on PlatformException catch (e) {
      debugPrint('[Battery] $e');
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
