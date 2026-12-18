import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/breakpoints.dart';
import '../config/theme.dart';
import '../widgets/desktop_side_nav.dart';
import '../providers/auth_provider.dart';
import '../providers/challenge_provider.dart';
import '../providers/step_provider.dart';
import '../providers/xp_provider.dart';
import '../providers/gym_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/route_provider.dart';
import '../providers/tracking_provider.dart';
import 'menu_screen.dart';
import 'home_screen.dart';
import 'gym/gym_screen.dart';
import 'gym/workout_screen.dart';
import '../services/workout_draft.dart';
import 'chat/chat_screen.dart';
import 'tracking/live_hub_screen.dart';
import 'coach/weekly_checkin_screen.dart';
import 'panel/club_panel_screen.dart';
import 'panel/coach_panel_screen.dart';
import 'tracking/run_compare_screen.dart';
import '../services/coach_reminders.dart';
import '../services/outing_reminders.dart';
import 'run_features/outings/outing_detail_screen.dart';

class MainShell extends StatefulWidget {
  /// Pestaña inicial (p. ej. [tabCoachPanel] al entrar por "Soy coach").
  final int initialTab;
  const MainShell({super.key, this.initialTab = 0});

  static const tabHome = 0;
  static const tabRun = 1;
  static const tabGym = 2;
  static const tabCoach = 3;
  static const tabProfile = 4;

  /// Solo en el layout de escritorio (Panel): gestión de clubes a dos
  /// columnas. En móvil los clubes siguen en Perfil → Comunidad.
  static const tabClubs = 5;

  /// Solo en escritorio: comparar carreras (en móvil se abre desde el
  /// detalle de una carrera).
  static const tabAnalysis = 6;

  /// Solo en escritorio: panel del coach (grupos que dirijo, carga y
  /// cumplimiento de cada atleta). En móvil se abre desde el club.
  static const tabCoachPanel = 7;

  @override
  State<MainShell> createState() => _MainShellState();
}

class MainShellScope extends InheritedWidget {
  final void Function(int) goToTab;

  const MainShellScope({
    super.key,
    required this.goToTab,
    required super.child,
  });

  static MainShellScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MainShellScope>();

  @override
  bool updateShouldNotify(MainShellScope oldWidget) =>
      goToTab != oldWidget.goToTab;
}

class _MainShellState extends State<MainShell>
    with SingleTickerProviderStateMixin {
  late int _currentIndex = widget.initialTab;

  // Fundido corto al cambiar de tab. Se anima el IndexedStack completo con
  // FadeTransition (no reconstruye hijos) para conservar el estado de cada tab.
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );

  // Tabs ya abiertos al menos una vez. Antes el IndexedStack construía los
  // 5 tabs al iniciar y cada uno pedía sus datos a la vez (~13 peticiones
  // simultáneas a un Render gratis con muy poca CPU): todo se sentía lento.
  // Ahora cada tab se construye al visitarlo y luego conserva su estado.
  late final Set<int> _visited = {0, widget.initialTab};

  void _goToTab(int index) {
    if (index == _currentIndex) return;
    setState(() {
      _currentIndex = index;
      _visited.add(index);
    });
    _fade.forward(from: 0.35);
  }

  @override
  void dispose() {
    CoachReminders.instance.tapped.removeListener(_onReminderTap);
    _fade.dispose();
    super.dispose();
  }

  // Orden de las pestañas (ver MainShell.tab*): Inicio · Deportes · Gimnasio ·
  // Coach · Perfil. Cada dominio tiene su pestaña; lo secundario vive dentro.
  final List<Widget> _screens = const [
    HomeScreen(),
    LiveHubScreen(),
    GymScreen(),
    ChatScreen(),
    MenuScreen(),
    ClubPanelScreen(),
    RunCompareScreen(embedded: true),
    CoachHomeScreen(embedded: true),
  ];

  /// Pestañas que se ven a pantalla completa en escritorio (las demás están
  /// diseñadas para móvil y se centran con un ancho máximo).
  static const Set<int> _fullWidthTabs = {MainShell.tabClubs, MainShell.tabAnalysis, MainShell.tabCoachPanel};

  static const List<SideNavItem> _sideNavItems = [
    SideNavItem(icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Inicio'),
    SideNavItem(icon: Icons.directions_run_outlined, selectedIcon: Icons.directions_run, label: 'Deportes'),
    SideNavItem(icon: Icons.fitness_center_outlined, selectedIcon: Icons.fitness_center, label: 'Gimnasio'),
    SideNavItem(icon: Icons.chat_bubble_outline, selectedIcon: Icons.chat_bubble, label: 'Coach'),
    SideNavItem(icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Perfil'),
    SideNavItem(icon: Icons.groups_outlined, selectedIcon: Icons.groups, label: 'Clubes', section: 'Panel'),
    SideNavItem(icon: Icons.insights_outlined, selectedIcon: Icons.insights, label: 'Comparar carreras'),
    SideNavItem(icon: Icons.assignment_ind_outlined, selectedIcon: Icons.assignment_ind, label: 'Panel del coach'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initProviders();
      _onReminderTap(); // la app pudo abrirse desde una notificación
      _resumeWorkout();
    });
    CoachReminders.instance.tapped.addListener(_onReminderTap);
  }

  /// Tocar un recordatorio del coach: Inicio (donde pregunta "¿cómo te fue?")
  /// o el check-in del domingo. Uno de salida abre su detalle.
  void _onReminderTap() {
    final payload = CoachReminders.instance.tapped.value;
    if (payload == null || !mounted) return;
    CoachReminders.instance.tapped.value = null;
    if (payload.startsWith('outing:')) {
      // 'outing:<clubId>:<outingId>' → detalle de la salida (para marcar "Llegué").
      final parts = payload.split(':');
      if (parts.length == 3) {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => OutingDetailScreen(clubId: parts[1], outingId: parts[2])));
      }
      return;
    }
    _goToTab(MainShell.tabHome);
    if (payload == 'weekly') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WeeklyCheckinScreen()));
    }
  }

  /// Entrenamiento de gimnasio que quedó a medias (Android cerró la app en
  /// segundo plano): se reabre donde estaba, con sus series y su reloj.
  Future<void> _resumeWorkout() async {
    if (context.read<AuthProvider>().token == null || WorkoutScreen.isOpen) return;
    final draft = await WorkoutDraftStore.load();
    if (draft == null || !mounted || WorkoutScreen.isOpen) return;
    final screen = WorkoutScreen.fromDraft(draft);
    if (screen == null) {
      WorkoutDraftStore.clear();
      return;
    }
    _goToTab(MainShell.tabGym);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Recuperamos tu entrenamiento sin terminar')),
    );
  }

  void _initProviders() {
    final auth = context.read<AuthProvider>();
    if (auth.token == null) return;

    final token = auth.token!;
    context.read<ChallengeProvider>().setToken(token);
    context.read<ChallengeProvider>().loadChallenges();
    context.read<StepProvider>().setToken(token);
    context.read<StepProvider>().loadTodaySteps();
    context.read<XpProvider>().setToken(token);
    context.read<XpProvider>().loadXp();
    context.read<GymProvider>().setToken(token);
    context.read<ChatProvider>().setToken(token);
    context.read<ChatProvider>().loadHistory();
    context.read<RouteProvider>().setToken(token);
    // Puntos de carreras que quedaron guardados en el celular (antes se
    // subían al construir la pestaña Tracking, que ahora es diferida).
    context.read<TrackingProvider>().uploadSavedLocations();
    // Avisos de las salidas grupales a las que dije "voy" (solo móvil).
    OutingReminders.instance.sync();
  }

  Widget _tabStack({required bool wide}) {
    return FadeTransition(
      opacity: CurvedAnimation(parent: _fade, curve: Curves.easeOut),
      child: IndexedStack(
        index: _currentIndex,
        children: [
          for (var i = 0; i < _screens.length; i++)
            if (!_visited.contains(i))
              const SizedBox.shrink()
            else if (wide && !_fullWidthTabs.contains(i))
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: Breakpoints.content),
                  child: _screens[i],
                ),
              )
            else
              _screens[i],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = Breakpoints.isWide(context);
    // Si la ventana se achica estando en una pestaña solo de escritorio,
    // volvemos a Perfil (donde viven los clubes en móvil).
    if (!wide && _currentIndex >= 5) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goToTab(MainShell.tabProfile);
      });
    }
    return MainShellScope(
      goToTab: _goToTab,
      child: wide ? _buildWide() : _buildNarrow(),
    );
  }

  /// Escritorio / Panel: menú lateral + contenido.
  Widget _buildWide() {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Row(
          children: [
            DesktopSideNav(items: _sideNavItems, selectedIndex: _currentIndex, onSelected: _goToTab),
            Expanded(child: _tabStack(wide: true)),
          ],
        ),
      ),
    );
  }

  /// Móvil: barra inferior de 5 pestañas.
  Widget _buildNarrow() {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(child: _tabStack(wide: false)),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
        child: NavigationBar(
          selectedIndex: _currentIndex.clamp(0, MainShell.tabProfile),
          onDestinationSelected: _goToTab,
          animationDuration: const Duration(milliseconds: 200),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Inicio',
            ),
            NavigationDestination(
              key: ValueKey('bottomNavTracking'),
              icon: Icon(Icons.directions_run_outlined),
              selectedIcon: Icon(Icons.directions_run),
              label: 'Deportes',
            ),
            NavigationDestination(
              icon: Icon(Icons.fitness_center_outlined),
              selectedIcon: Icon(Icons.fitness_center),
              label: 'Gimnasio',
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: Icon(Icons.chat_bubble),
              label: 'Coach',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Perfil',
            ),
          ],
        ),
      ),
    );
  }
}
