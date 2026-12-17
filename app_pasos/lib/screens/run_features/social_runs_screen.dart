import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/theme.dart';
import '../../services/run_features_api.dart';
import '../../utils/social_runs.dart';
import 'rf_common.dart';

/// Social runs y carreras cerca del usuario, de un catálogo externo al que se
/// enlaza en cada tarjeta (ver docs/SOCIAL_RUNS.md).
class SocialRunsScreen extends StatefulWidget {
  const SocialRunsScreen({super.key});

  @override
  State<SocialRunsScreen> createState() => _SocialRunsScreenState();
}

class _SocialRunsScreenState extends State<SocialRunsScreen> {
  static const _radii = [10, 25, 50];

  int? _radiusKm = 25; // null = todo el Perú
  bool _onlySocial = true;
  bool _onlyFree = false;
  ({double lat, double lng})? _pos;
  bool _askedLocation = false;
  Key _reloadKey = UniqueKey();

  void _set(VoidCallback change) => setState(() {
        change();
        _reloadKey = UniqueKey();
      });

  /// Ubicación redondeada a ~1 km: alcanza para el radio y no expone la exacta.
  Future<void> _locate() async {
    _askedLocation = true;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      Position? p;
      try {
        p = await Geolocator.getLastKnownPosition();
      } catch (_) {
        // No existe en la web: se pide la actual.
      }
      p ??= await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.low))
          .timeout(const Duration(seconds: 10));
      _pos = (lat: double.parse(p.latitude.toStringAsFixed(2)), lng: double.parse(p.longitude.toStringAsFixed(2)));
    } catch (_) {
      // Sin ubicación se muestra todo el Perú.
    }
  }

  Future<Map<String, dynamic>> _load() async {
    if (_pos == null && !_askedLocation) {
      await _locate();
      if (mounted) setState(() {}); // los filtros de radio dependen de la ubicación
    }
    final pos = _pos;
    return RunFeaturesApi.instance.get('/social-runs', {
      if (pos != null) 'lat': '${pos.lat}',
      if (pos != null) 'lng': '${pos.lng}',
      if (pos != null && _radiusKm != null) 'radiusKm': '$_radiusKm',
      if (_onlySocial) 'kind': 'social',
      if (_onlyFree) 'free': '1',
    });
  }

  Widget _filters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        spacing: 8,
        children: [
          if (_pos != null) ...[
            for (final r in _radii)
              ChoiceChip(label: Text('$r km'), selected: _radiusKm == r, onSelected: (_) => _set(() => _radiusKm = r)),
            ChoiceChip(label: const Text('Todo el Perú'), selected: _radiusKm == null, onSelected: (_) => _set(() => _radiusKm = null)),
          ] else
            ActionChip(
              avatar: const Icon(Icons.near_me, size: 16),
              label: const Text('Usar mi ubicación'),
              onPressed: () => _set(() => _askedLocation = false),
            ),
          FilterChip(label: const Text('Solo social runs'), selected: _onlySocial, onSelected: (v) => _set(() => _onlySocial = v)),
          FilterChip(label: const Text('Gratis'), selected: _onlyFree, onSelected: (v) => _set(() => _onlyFree = v)),
        ],
      ),
    );
  }

  Widget _empty(Map<String, dynamic> d) {
    final nearest = (d['nearestKm'] as num?)?.round();
    final syncing = d['syncing'] == true && nearest == null;
    return RfEmpty(
      icon: Icons.groups_outlined,
      title: syncing ? 'Buscando social runs' : 'No hay social runs con estos filtros',
      subtitle: syncing
          ? 'Estamos actualizando la lista. Desliza hacia abajo en un par de minutos.'
          : nearest != null && _radiusKm != null
              ? 'El más cercano está a unos $nearest km.'
              : 'Prueba quitando algún filtro.',
      action: !syncing && _pos != null && _radiusKm != null
          ? OutlinedButton(onPressed: () => _set(() => _radiusKm = null), child: const Text('Ver todo el Perú'))
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Social runs')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _filters(),
          Expanded(
            child: LoadBuilder<Map<String, dynamic>>(
              key: _reloadKey,
              load: _load,
              builder: (context, d, reload) {
                final runs = [
                  for (final r in (d['runs'] as List? ?? const [])) SocialRun.fromJson(Map<String, dynamic>.from(r as Map)),
                ];
                final source = Map<String, dynamic>.from(d['source'] as Map);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    if (runs.isEmpty) _empty(d),
                    for (final r in runs)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SocialRunCard(run: r, sourceName: source['name'].toString()),
                      ),
                    SocialRunsCredit(name: source['name'].toString(), url: source['url'].toString()),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _open(BuildContext context, Uri uri) async {
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) rfSnack(context, 'No se pudo abrir el enlace');
}

class SocialRunCard extends StatelessWidget {
  final SocialRun run;
  final String sourceName;
  const SocialRunCard({super.key, required this.run, required this.sourceName});

  @override
  Widget build(BuildContext context) {
    final details = [
      if (!run.isSocial) 'Carrera',
      if (run.trail) 'Trail',
      if (run.distancesKm.isNotEmpty) run.distancesLabel,
      if (run.priceLabel != null) run.priceLabel!,
    ].join(' · ');
    final muted = AppTheme.bodySmall.copyWith(color: AppTheme.grey);
    return RfCard(
      onTap: () => _open(context, Uri.parse(run.url)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(run.whenLabel, style: AppTheme.mono(size: 12, color: AppTheme.primary))),
              if (run.awayLabel != null) Text(run.awayLabel!, style: AppTheme.mono(size: 12)),
            ],
          ),
          const SizedBox(height: 6),
          Text(run.name, style: AppTheme.titleMedium),
          if (run.organizer.isNotEmpty) Text(run.organizer, style: muted),
          if (run.whereLabel.isNotEmpty) ...[const SizedBox(height: 6), Text(run.whereLabel, style: AppTheme.bodySmall)],
          if (details.isNotEmpty) ...[const SizedBox(height: 2), Text(details, style: AppTheme.bodySmall)],
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => _open(context, Uri.parse(run.url)),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text('Ver en $sourceName'),
              ),
              if (run.whereLabel.isNotEmpty)
                TextButton.icon(
                  onPressed: () => _open(context, run.mapsUri),
                  icon: const Icon(Icons.place_outlined, size: 16),
                  label: const Text('Mapa'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Crédito de la fuente y aviso de confirmar los datos.
class SocialRunsCredit extends StatelessWidget {
  final String name;
  final String url;
  const SocialRunsCredit({super.key, required this.name, required this.url});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 8),
        Text(
          'Confirma fecha, hora y lugar con el organizador antes de ir. «~» indica distancia al centro del distrito.',
          textAlign: TextAlign.center,
          style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
        ),
        TextButton(onPressed: () => _open(context, Uri.parse(url)), child: Text('Fuente: $name')),
      ],
    );
  }
}
