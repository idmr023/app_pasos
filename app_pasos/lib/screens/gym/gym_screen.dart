import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gym_provider.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/loading_states.dart';
import '../../widgets/neon_button.dart';
import 'exercise_library_screen.dart';
import 'routine_config_screen.dart';
import 'routine_confirm_screen.dart';
import 'routine_detail_screen.dart';
import '../../widgets/ui_kit.dart' show NavRow, RowGroup, pushScreen;
import '../run_features/week_calendar_screen.dart';
import 'warmup_player_screen.dart';
import 'routine_import_screen.dart';

class GymScreen extends StatefulWidget {
  const GymScreen({super.key});

  @override
  State<GymScreen> createState() => _GymScreenState();
}

class _GymScreenState extends State<GymScreen> {
  bool _hasLoaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  void _loadData() {
    if (_hasLoaded) return;
    _hasLoaded = true;
    final token = context.read<AuthProvider>().token;
    if (token == null) return;
    final gym = context.read<GymProvider>();
    gym.setToken(token);
    gym.loadExercises(reset: true);
    gym.loadRoutines();
    gym.loadPersonalRecords();
    gym.loadWeightAchievements();
    gym.loadStreak().then((_) => gym.loadQuote());
  }

  Future<void> _createRoutineFlow() async {
    final selectedIds = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => const ExerciseLibraryScreen(selectionMode: true),
      ),
    );
    if (selectedIds == null || selectedIds.isEmpty || !mounted) return;

    final gym = context.read<GymProvider>();
    final selectedExercises = gym.exercises
        .where((e) => selectedIds.contains(e.id))
        .toList();
    if (selectedExercises.isEmpty) return;

    final config = await Navigator.push<RoutineConfigResult>(
      context,
      MaterialPageRoute(
        builder: (_) => RoutineConfigScreen(selectedExercises: selectedExercises),
      ),
    );
    if (config == null || !mounted) return;

    final saved = await Navigator.push<bool>(      context,
      MaterialPageRoute(
        builder: (_) => RoutineConfirmScreen(
          routineName: config.name,
          selectedExercises: selectedExercises,
          globalSets: config.sets,
          globalReps: config.reps,
          globalRestTime: config.restTime,
        ),
      ),
    );
    if (saved == true && mounted) _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final gym = context.watch<GymProvider>();

    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _buildHeader(gym)),
            if (gym.currentQuote != null)
              SliverToBoxAdapter(child: _buildQuoteBanner(gym)),
            SliverToBoxAdapter(child: _buildStreakCard(gym)),
            SliverToBoxAdapter(child: _buildActions()),
            SliverToBoxAdapter(child: _buildSectionTitle('MIS RUTINAS')),
            if (gym.isLoading)
              const SliverToBoxAdapter(child: Padding(
                padding: EdgeInsets.all(32),
                child: AppLoading(),
              ))
            else if (gym.routines.isEmpty)
              SliverToBoxAdapter(child: _buildEmptyRoutines())
            else
              SliverToBoxAdapter(child: _buildRoutinesList(gym)),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(GymProvider gym) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Gimnasio', style: AppTheme.displayMedium),
            const SizedBox(height: 4),
            Text('Rutinas, racha y progresión de carga', style: AppTheme.bodyMedium),
          ]),
        ),
        TextButton.icon(
          icon: const Icon(Icons.import_export, size: 18),
          label: const Text('Importar'),
          onPressed: () => showRoutineCsvMenu(context),
        ),
      ]),
    );
  }

  Widget _buildQuoteBanner(GymProvider gym) {
    final quote = gym.currentQuote!;
    final type = quote['type'] as String? ?? 'streak';
    final isAnniversary = type == 'anniversary';
    final color = isAnniversary ? AppTheme.gold : AppTheme.tertiary;
    final icon = isAnniversary ? Icons.celebration : Icons.bolt;
    final label = isAnniversary ? 'ANIVERSARIO' : 'RACHA';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        // Borde de colores distintos: sin radio (Flutter no los combina).
        color: AppTheme.surface,
        border: Border(left: BorderSide(color: color, width: 3), top: const BorderSide(color: AppTheme.border), right: const BorderSide(color: AppTheme.border), bottom: const BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  quote['text'] as String? ?? '',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStreakCard(GymProvider gym) {
    return GlassCard(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Icon(Icons.local_fire_department,
            size: 40,
            color: gym.streak > 0 ? AppTheme.primary : AppTheme.darkGrey),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  gym.streak > 0
                      ? '${gym.streak} ${gym.streak == 1 ? 'semana' : 'semanas'} seguidas'
                      : 'Sin racha aún',
                  style: AppTheme.titleMedium,
                ),
                Text(
                  gym.currentWeekChecked
                      ? '✓ Esta semana ya entrenaste'
                      : 'Entrena esta semana para mantener tu racha',
                  style: AppTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActions() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(children: [
        Row(
        children: [
          Expanded(
            child: NeonButton(
              label: 'Nueva rutina',
              icon: Icons.add,
              onPressed: _createRoutineFlow,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 50,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.search, size: 18),
                label: const Text('Ejercicios'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ExerciseLibraryScreen()),
                ),
              ),
            ),
          ),
        ],
        ),
        const SizedBox(height: 12),
        RowGroup(margin: EdgeInsets.zero, children: [
          NavRow(
            icon: Icons.self_improvement,
            title: 'Calentamientos',
            subtitle: 'Brazos, piernas, cuerpo completo, correr, nadar y bici',
            onTap: () => pushScreen(context, const WarmupsScreen()),
          ),
          NavRow(
            icon: Icons.calendar_today_outlined,
            title: 'Mi semana',
            subtitle: 'Gimnasio y carreras en un calendario',
            onTap: () => pushScreen(context, const WeekCalendarScreen()),
          ),
        ]),
      ]),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(title, style: AppTheme.labelLarge),
    );
  }

  Widget _buildEmptyRoutines() {
    return const EmptyStateCard(
      icon: Icons.fitness_center_outlined,
      title: 'No tienes rutinas',
      subtitle: 'Crea tu primera rutina o toca «Importar»: pega tu rutina con ayuda de tu IA o sube un .csv',
    );
  }

  Widget _buildRoutinesList(GymProvider gym) {
    return Column(
      children: gym.routines.map((r) => _buildRoutineCard(r)).toList(),
    );
  }

  Widget _buildRoutineCard(routine) {
    final exerciseCount = routine.exercises.length;
    return GlassCard(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      // Ver la rutina (ejercicios, editar, eliminar, iniciar). El provider se
      // actualiza solo al editar o eliminar.
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => RoutineDetailScreen(routine: routine)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: routine.isWarmup
                  ? AppTheme.tertiary.withValues(alpha: 0.1)
                  : AppTheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(
              routine.isWarmup ? Icons.whatshot : Icons.fitness_center,
              color: routine.isWarmup ? AppTheme.tertiary : AppTheme.primary,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(routine.name, style: AppTheme.titleMedium, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text(
                  '$exerciseCount ejercicios${routine.isWarmup ? ' · Calentamiento' : ''}',
                  style: AppTheme.bodySmall,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: AppTheme.darkGrey),
        ],
      ),
    );
  }
}