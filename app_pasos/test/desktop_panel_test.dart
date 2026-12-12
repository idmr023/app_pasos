import 'package:app_pasos/config/breakpoints.dart';
import 'package:app_pasos/screens/run_features/club_members_screen.dart';
import 'package:app_pasos/widgets/desktop_side_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const items = [
    SideNavItem(icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Inicio'),
    SideNavItem(icon: Icons.groups_outlined, selectedIcon: Icons.groups, label: 'Clubes', section: 'Panel'),
  ];

  testWidgets('DesktopSideNav muestra destinos, sección y avisa al tocar', (tester) async {
    int? tapped;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [DesktopSideNav(items: items, selectedIndex: 0, onSelected: (i) => tapped = i)],
          ),
        ),
      ),
    );
    expect(find.text('Inicio'), findsOneWidget);
    expect(find.text('PANEL'), findsOneWidget);
    // Activo: ícono relleno; inactivo: contorno.
    expect(find.byIcon(Icons.home), findsOneWidget);
    expect(find.byIcon(Icons.groups_outlined), findsOneWidget);
    await tester.tap(find.text('Clubes'));
    expect(tapped, 1);
  });

  testWidgets('Breakpoints.isWide cambia en 900 px', (tester) async {
    late bool wide;
    Future<void> at(double w) async {
      tester.view.physicalSize = Size(w, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              wide = Breakpoints.isWide(c);
              return const SizedBox();
            },
          ),
        ),
      );
    }

    addTearDown(tester.view.reset);
    await at(899);
    expect(wide, isFalse);
    await at(900);
    expect(wide, isTrue);
  });

  test('etiquetas de rol de club', () {
    expect(clubRoleLabel('owner'), 'Creador');
    expect(clubRoleLabel('admin'), 'Organizador');
    expect(clubRoleLabel('member'), 'Miembro');
    expect(clubRoleLabel(null), 'Miembro');
  });
}
