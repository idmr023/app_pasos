import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/api.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/tracking_provider.dart';
import '../../services/run_features_api.dart';
import '../../services/safety_monitor.dart';
import '../../services/tts_service.dart';
import '../../services/voice_coach_service.dart';
import '../../utils/safety.dart';
import '../../utils/voice_coach.dart';

/// Botones flotantes del corredor: 🎙️ Coach de voz ("¿cómo voy?") y 🆘 SOS.
/// También vigila caídas e inactividad (si el usuario lo activó en Seguridad)
/// y pregunta "¿Estás bien?" antes de avisar.
class RunnerSafetyControls extends StatefulWidget {
  final String roomCode;
  final double goalDistance;

  const RunnerSafetyControls({super.key, required this.roomCode, required this.goalDistance});

  @override
  State<RunnerSafetyControls> createState() => _RunnerSafetyControlsState();
}

class _RunnerSafetyControlsState extends State<RunnerSafetyControls> {
  static const _answerSeconds = 30;

  late final TrackingProvider _tracking;
  SafetyMonitor? _monitor;
  List<Map<String, dynamic>>? _contacts;
  bool _listening = false;
  bool _alertOpen = false;

  @override
  void initState() {
    super.initState();
    _tracking = context.read<TrackingProvider>();
    _tracking.addListener(_onTick);
    _initSafety();
  }

  Future<void> _initSafety() async {
    SafetySettings settings;
    try {
      settings = await SafetySettings.load();
    } catch (_) {
      return; // sin almacenamiento (tests/web raros): solo botones manuales
    }
    _loadContacts();
    if (!mounted || (!settings.fallDetection && !settings.inactivityAlert)) return;
    _monitor = SafetyMonitor(settings: settings, onAlert: _onAutoAlert)..start();
  }

  Future<void> _loadContacts() async {
    try {
      final d = await RunFeaturesApi.instance.contacts();
      _contacts = (d['contacts'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      _contacts ??= [];
    }
  }

  void _onTick() => _monitor?.updateDistance(_tracking.currentDistance * 1000);

  @override
  void dispose() {
    _tracking.removeListener(_onTick);
    _monitor?.dispose();
    VoiceCoachService.instance.cancel();
    super.dispose();
  }

  // ───────────────────────── Coach de voz ─────────────────────────

  RunSnapshot _snapshot() {
    final p = _tracking;
    final loc = p.currentRunnerLocation;
    final speed = (loc?['speed'] as num?)?.toDouble();
    final km = p.currentDistance;
    final sec = p.elapsedTime.inSeconds;
    double? remaining;
    if (p.routeProgress != null) {
      remaining = p.routeProgress!.remainingMeters / 1000;
    } else if (widget.goalDistance > 0) {
      remaining = (widget.goalDistance - km).clamp(0, 1000).toDouble();
    }
    return RunSnapshot(
      distanceKm: km,
      elapsed: p.elapsedTime,
      currentPaceMinKm: speed != null && speed > 0.5 ? 1000 / speed / 60 : null,
      avgPaceMinKm: km > 0.05 && sec > 0 ? sec / 60 / km : null,
      remainingKm: remaining,
    );
  }

  Future<void> _askCoach() async {
    if (_listening) return;
    HapticFeedback.selectionClick();
    setState(() => _listening = true);
    String? heard;
    try {
      heard = await VoiceCoachService.instance.listenOnce();
    } finally {
      if (mounted) setState(() => _listening = false);
    }
    final query = heard == null ? VoiceQuery.status : parseVoiceQuery(heard);
    TtsService().enqueue(voiceAnswer(query, _snapshot()));
  }

  // ───────────────────────── SOS ─────────────────────────

  String get _liveUrl {
    final base = ApiConfig.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
    return '$base/track/${widget.roomCode}';
  }

  ({double? lat, double? lng}) get _pos {
    final loc = _tracking.currentRunnerLocation;
    return (lat: (loc?['latitude'] as num?)?.toDouble(), lng: (loc?['longitude'] as num?)?.toDouble());
  }

  String _message(SosReason reason) {
    final user = context.read<AuthProvider>().user;
    final name = (user?.displayName.isNotEmpty ?? false) ? user!.displayName : (user?.username ?? 'Un corredor');
    final pos = _pos;
    return buildSosMessage(name: name, reason: reason, lat: pos.lat, lng: pos.lng, liveUrl: _liveUrl);
  }

  /// Guarda la alerta y avisa a los espectadores (best-effort, sin bloquear).
  void _notifyServer(SosReason reason) {
    final pos = _pos;
    RunFeaturesApi.instance.post('/safety/sos', {
      'roomCode': widget.roomCode,
      'reason': reason.name,
      'latitude': pos.lat,
      'longitude': pos.lng,
    }).catchError((Object e) {
      debugPrint('[SOS] No se pudo avisar al servidor: $e');
      return <String, dynamic>{};
    });
  }

  Future<bool> _openWhatsApp(String phone, String message) async {
    try {
      return await launchUrl(whatsappUri(phone, message), mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// SOS manual: elige a quién avisar.
  Future<void> _manualSos() async {
    HapticFeedback.heavyImpact();
    await _loadContacts();
    if (!mounted) return;
    final message = _message(SosReason.manual);
    final contacts = _contacts ?? const [];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('🆘 Enviar SOS', style: AppTheme.headlineMedium, textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text(
                'Se envía tu ubicación y el enlace en vivo. Tus espectadores también ven la alerta.',
                style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              if (contacts.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('No tienes contactos de emergencia. Agrégalos en Explorar → Seguridad SOS.', textAlign: TextAlign.center),
                ),
              for (final c in contacts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366), minimumSize: const Size.fromHeight(48)),
                    onPressed: () async {
                      _notifyServer(SosReason.manual);
                      final ok = await _openWhatsApp(c['phone'].toString(), message);
                      if (!ok && ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('No se pudo abrir WhatsApp')));
                      }
                    },
                    icon: const Icon(Icons.chat),
                    label: Text('WhatsApp a ${c['name']}'),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () {
                  _notifyServer(SosReason.manual);
                  Share.share(message);
                },
                icon: const Icon(Icons.share),
                label: const Text('Enviar por otra app'),
              ),
              TextButton(
                onPressed: () {
                  RunFeaturesApi.instance.post('/safety/sos/resolve', {'roomCode': widget.roomCode}).catchError((Object _) => <String, dynamic>{});
                  Navigator.pop(ctx);
                },
                child: const Text('Estoy bien / cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Caída o inactividad: "¿Estás bien?" con cuenta atrás.
  Future<void> _onAutoAlert(SosReason reason) async {
    if (!mounted || _alertOpen) return;
    _alertOpen = true;
    HapticFeedback.vibrate();
    TtsService().enqueue(reason == SosReason.fall
        ? '¿Estás bien? Detecté una posible caída. Toca Estoy bien o enviaré un SOS en $_answerSeconds segundos.'
        : '¿Estás bien? No te has movido en un rato. Toca Estoy bien o enviaré un SOS en $_answerSeconds segundos.');
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AreYouOkDialog(reason: reason, seconds: _answerSeconds),
    );
    _alertOpen = false;
    if (!mounted) return;
    if (ok == true) {
      _monitor?.acknowledge(_tracking.currentDistance * 1000);
      return;
    }
    // Sin respuesta (o "Enviar SOS"): aviso a espectadores + WhatsApp al primer contacto.
    _notifyServer(reason);
    TtsService().enqueue('Enviando SOS a tus contactos.');
    await _loadContacts();
    final first = (_contacts ?? const []).isEmpty ? null : _contacts!.first;
    if (first != null) {
      await _openWhatsApp(first['phone'].toString(), _message(reason));
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Alerta enviada a tus espectadores. Agrega contactos de emergencia en Seguridad SOS.')),
      );
    }
    _monitor?.acknowledge(_tracking.currentDistance * 1000);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton.small(
          heroTag: 'voiceCoach',
          tooltip: 'Coach de voz: "¿cómo voy?"',
          backgroundColor: _listening ? AppTheme.secondary : AppTheme.surfaceAlt,
          onPressed: _askCoach,
          child: Icon(_listening ? Icons.hearing : Icons.mic, color: Colors.white),
        ),
        const SizedBox(height: 10),
        FloatingActionButton.small(
          heroTag: 'sos',
          tooltip: 'SOS',
          backgroundColor: AppTheme.error,
          onPressed: _manualSos,
          child: const Text('SOS', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.white, fontSize: 12)),
        ),
      ],
    );
  }
}

class _AreYouOkDialog extends StatefulWidget {
  final SosReason reason;
  final int seconds;
  const _AreYouOkDialog({required this.reason, required this.seconds});

  @override
  State<_AreYouOkDialog> createState() => _AreYouOkDialogState();
}

class _AreYouOkDialogState extends State<_AreYouOkDialog> {
  late int _left = widget.seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_left <= 1) {
        t.cancel();
        Navigator.of(context).pop(false);
        return;
      }
      setState(() => _left--);
      if (_left % 5 == 0) HapticFeedback.vibrate();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('¿Estás bien?', textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.reason == SosReason.fall ? 'Detectamos una posible caída.' : 'No te has movido en varios minutos.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text('$_left', style: AppTheme.displayLarge.copyWith(color: AppTheme.error)),
          const Text('segundos para enviar SOS', textAlign: TextAlign.center),
        ],
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          style: TextButton.styleFrom(foregroundColor: AppTheme.error),
          child: const Text('Enviar SOS'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(backgroundColor: AppTheme.tertiary, minimumSize: const Size(140, 52)),
          child: const Text('Estoy bien', style: TextStyle(fontSize: 18)),
        ),
      ],
    );
  }
}
