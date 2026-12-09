import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../services/safety_monitor.dart';
import '../../utils/safety.dart';
import 'rf_common.dart';

/// Contactos de emergencia (máx. 3) y detección automática de caída o
/// inactividad durante la carrera.
class SafetyScreen extends StatefulWidget {
  const SafetyScreen({super.key});

  @override
  State<SafetyScreen> createState() => _SafetyScreenState();
}

class _SafetyScreenState extends State<SafetyScreen> {
  final _names = List.generate(3, (_) => TextEditingController());
  final _phones = List.generate(3, (_) => TextEditingController());
  SafetySettings _settings = const SafetySettings();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _settings = await SafetySettings.load();
      final d = await RunFeaturesApi.instance.contacts();
      final list = (d['contacts'] as List).cast<Map>();
      for (var i = 0; i < list.length && i < 3; i++) {
        _names[i].text = list[i]['name']?.toString() ?? '';
        _phones[i].text = '+${list[i]['phone']}';
      }
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final contacts = <Map<String, String>>[];
    for (var i = 0; i < 3; i++) {
      final phone = _phones[i].text.trim();
      if (phone.isEmpty && _names[i].text.trim().isEmpty) continue;
      if (normalizePhone(phone).isEmpty) {
        rfSnack(context, 'Revisa el teléfono de ${_names[i].text.trim().isEmpty ? 'contacto ${i + 1}' : _names[i].text.trim()} (ej. +51 999 888 777)');
        return;
      }
      contacts.add({'name': _names[i].text.trim(), 'phone': phone});
    }
    setState(() => _saving = true);
    try {
      await RunFeaturesApi.instance.put('/safety/contacts', {'contacts': contacts});
      await _settings.save();
      if (mounted) rfSnack(context, 'Guardado ✅');
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Seguridad SOS')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                RfCard(
                  color: AppTheme.error.withValues(alpha: 0.12),
                  child: Text(
                    'Durante una carrera, el botón 🆘 abre WhatsApp con tu ubicación (Google Maps) y el enlace en vivo '
                    'para que te sigan. Tus espectadores también reciben la alerta.',
                    style: AppTheme.bodyMedium,
                  ),
                ),
                const RfSectionTitle('Contactos de emergencia'),
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(controller: _names[i], decoration: InputDecoration(labelText: 'Nombre ${i + 1}'), maxLength: 40),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _phones[i],
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(labelText: 'WhatsApp', hintText: '+51 999 888 777'),
                            maxLength: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                const RfSectionTitle('Detección automática'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Detectar caídas'),
                  subtitle: const Text('Con el acelerómetro: caída + quedarte quieto. Te pregunto "¿Estás bien?" antes de avisar.'),
                  value: _settings.fallDetection,
                  onChanged: (v) => setState(() => _settings = SafetySettings(
                        fallDetection: v,
                        inactivityAlert: _settings.inactivityAlert,
                        inactivityMinutes: _settings.inactivityMinutes,
                      )),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Avisar si dejo de moverme'),
                  subtitle: Text('Si no avanzas en ${_settings.inactivityMinutes} min durante una carrera.'),
                  value: _settings.inactivityAlert,
                  onChanged: (v) => setState(() => _settings = SafetySettings(
                        fallDetection: _settings.fallDetection,
                        inactivityAlert: v,
                        inactivityMinutes: _settings.inactivityMinutes,
                      )),
                ),
                if (_settings.inactivityAlert)
                  Slider(
                    value: _settings.inactivityMinutes.toDouble(),
                    min: 2,
                    max: 20,
                    divisions: 18,
                    label: '${_settings.inactivityMinutes} min',
                    onChanged: (v) => setState(() => _settings = SafetySettings(
                          fallDetection: _settings.fallDetection,
                          inactivityAlert: true,
                          inactivityMinutes: v.round(),
                        )),
                  ),
                Text(
                  'Si no respondes en 30 s, se avisa a tus espectadores y se abre WhatsApp con el mensaje listo para tu primer contacto.',
                  style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save),
                  label: const Text('Guardar'),
                ),
              ],
            ),
    );
  }
}
