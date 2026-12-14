import 'package:flutter/material.dart';

import '../config/breakpoints.dart';
import 'main_shell.dart';
import 'panel/coach_panel_screen.dart';

// Entrada "Soy coach" (Sprint 10). La web pública enlaza a la app web con
// `?entrada=coach` (o `#/coach`): login de coach y directo al Panel del
// coach. Misma cuenta y mismo backend que "Soy atleta". Ver docs/PUBLIC_WEB.md.

/// ¿La URL pide la entrada de coach? Mira la query y el fragmento
/// (`/app/?entrada=coach`, `/app/#/coach`, `/app/#/coach/login`).
bool isCoachEntry(Uri uri) {
  if (uri.queryParameters['entrada'] == 'coach') return true;
  final f = uri.fragment;
  if (f.isEmpty) return false;
  final frag = Uri.tryParse(f.startsWith('/') ? f : '/$f');
  if (frag == null) return false;
  return frag.queryParameters['entrada'] == 'coach' || (frag.pathSegments.isNotEmpty && frag.pathSegments.first == 'coach');
}

/// Abre la app en el Panel del coach: en escritorio, la pestaña del panel;
/// en el celular (no tiene esa pestaña), Inicio con el panel encima.
void openCoachHome(BuildContext context) {
  final wide = Breakpoints.isWide(context);
  final nav = Navigator.of(context);
  nav.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => MainShell(initialTab: wide ? MainShell.tabCoachPanel : MainShell.tabHome)),
    (_) => false,
  );
  if (!wide) nav.push(MaterialPageRoute(builder: (_) => const CoachHomeScreen()));
}
