import 'package:flutter/material.dart';

import '../screens/run_features/plan_screen.dart';
import '../services/run_features_api.dart';

/// "Hoy toca" del plan de entrenamiento en el hub (si hay plan activo).
class TodayPlanCard extends StatefulWidget {
  const TodayPlanCard({super.key});

  @override
  State<TodayPlanCard> createState() => _TodayPlanCardState();
}

class _TodayPlanCardState extends State<TodayPlanCard> {
  Map<String, dynamic>? _plan;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await RunFeaturesApi.instance.plan();
      if (mounted) setState(() => _plan = d['plan'] == null ? null : Map<String, dynamic>.from(d['plan'] as Map));
    } catch (_) {
      // Sin red: el hub sigue sin la tarjeta.
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _plan;
    if (p == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: TodaySessionTile(
        session: p['today'] as Map?,
        next: (p['progress'] as Map?)?['next'] as Map?,
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const PlanScreen()));
          await _load();
        },
      ),
    );
  }
}
