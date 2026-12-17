import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

class AuraCardComposer {
  static Future<ui.Image> loadImageFromBytes(Uint8List bytes) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, completer.complete);
    return completer.future;
  }

  static String formatPace(double paceInSecPerKm) {
    if (paceInSecPerKm <= 0) return '--';
    final min = (paceInSecPerKm / 60).floor();
    final sec = (paceInSecPerKm % 60).round();
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  static String formatDuration(int seconds) {
    if (seconds <= 0) return '--';
    final h = (seconds ~/ 3600);
    final m = (seconds % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}min';
  }

  static String formatDistance(double meters) {
    if (meters <= 0) return '0.0';
    return (meters / 1000).toStringAsFixed(1);
  }

  static String getDayOfWeekName(DateTime? date) {
    final d = date ?? DateTime.now();
    switch (d.weekday) {
      case 1: return 'L U N E S';
      case 2: return 'M A R T E S';
      case 3: return 'M I É R C O L E S';
      case 4: return 'J U E V E S';
      case 5: return 'V I E R N E S';
      case 6: return 'S Á B A D O';
      case 7: return 'D O M I N G O';
      default: return 'C A R R E R A';
    }
  }

  static String formatDateShort(DateTime? date) {
    final d = date ?? DateTime.now();
    final months = ['ENE', 'FEB', 'MAR', 'ABR', 'MAY', 'JUN', 'JUL', 'AGO', 'SEP', 'OCT', 'NOV', 'DIC'];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }
}
