import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../models/route.dart';
import '../../models/route_card_template.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/wallet_widgets.dart';
import '../../services/aura_card_service.dart';
import '../../services/route_service.dart';
import '../../widgets/aura_card_composer.dart';
import '../../widgets/aura_card_builder.dart';
import '../../widgets/route_texture_renderer.dart';
import '../routes/route_image_card_screen.dart';
import 'cover_editor_screen.dart';

/// "Estudio" (antes Share Aura): diseños para compartir una ruta guardada.
///
/// 1. Carga la ruta, el mapa 3D y la textura GPS una sola vez.
/// 2. Muestra la galería de [CoverEditorScreen] con todos los diseños a la
///    vez; tocar uno abre la vista grande con Descargar / Compartir / Editar.
/// 3. "Card con imagen" abre [RouteImageCardScreen].
class ShareAuraScreen extends StatefulWidget {
  final String routeId;

  const ShareAuraScreen({super.key, required this.routeId});

  @override
  State<ShareAuraScreen> createState() => _ShareAuraScreenState();
}

class _ShareAuraScreenState extends State<ShareAuraScreen> {
  AuraData? _auraData;
  ui.Image? _mapImage;
  bool _isLoading = true;
  String? _error;
  UserRoute? _loadedRoute;

  @override
  void initState() {
    super.initState();
    _loadAssets();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ensureWalletLoaded(context);
    });
  }

  Future<void> _loadAssets() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final auth = context.read<AuthProvider>();
      if (auth.token == null) throw Exception('No autenticado');

      final routeService = RouteService(auth.token!);
      final route = await routeService.getRoute(widget.routeId);

      // Mapa 3D (estilo oscuro, compartido por los moldes que usan mapa)
      ui.Image? mapImage;
      try {
        final mapBytes = await AuraCardService(auth.token!).downloadMapImageFromBackend(
          widget.routeId,
          template: TemplateType.cartografo.id,
          width: 1080,
          height: 1920,
        );
        mapImage = await AuraCardComposer.loadImageFromBytes(mapBytes);
      } catch (_) {
        mapImage = null; // Los moldes funcionan también sin mapa
      }

      // Textura "Río de Neón" para Distancia Rey
      final routeTexture = await RouteTextureRenderer.render(coordinates: route.coordinates);

      if (!mounted) return;
      setState(() {
        _auraData = AuraData(
          title: route.title,
          distanceKm: route.distance / 1000,
          pace: AuraCardComposer.formatPace(route.averagePace.toDouble()),
          duration: AuraCardComposer.formatDuration(route.duration),
          elevationGain: route.elevationGain,
          calories: route.calories,
          heartRate: route.averageHeartRate,
          date: route.startDate ?? DateTime.now(),
          coordinates: route.coordinates,
          routeTexture: routeTexture,
        );
        _loadedRoute = route;
        _mapImage = mapImage;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceAll('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  void _openImageCard() {
    final route = _loadedRoute;
    if (route == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RouteImageCardScreen(route: route)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _auraData;
    if (!_isLoading && _error == null && data != null) {
      // Galería con todos los diseños, vista previa y Descargar / Compartir.
      return CoverEditorScreen(
        data: data,
        mapImage: _mapImage,
        title: 'Estudio',
        subtitle: data.title,
        onImageCard: _openImageCard,
      );
    }
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        title: Text('Estudio', style: AppTheme.titleLarge),
      ),
      body: _error != null ? _buildError() : _buildLoading(),
    );
  }

  Widget _buildLoading() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primary),
          ),
          const SizedBox(height: 20),
          Text('PREPARANDO TU RUTA', style: AppTheme.labelLarge),
          const SizedBox(height: 6),
          Text('Mapa y trazado para tus diseños', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 32, color: AppTheme.error),
            const SizedBox(height: 14),
            Text('No se pudo cargar la ruta', style: AppTheme.titleMedium),
            const SizedBox(height: 6),
            Text(_error!,
                textAlign: TextAlign.center, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              onPressed: _loadAssets,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Reintentar'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.white,
                side: const BorderSide(color: AppTheme.border),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
