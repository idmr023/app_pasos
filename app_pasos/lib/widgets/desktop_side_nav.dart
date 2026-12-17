import 'package:flutter/material.dart';

import '../config/breakpoints.dart';
import '../config/theme.dart';

/// Un destino del menú lateral del Panel de escritorio.
class SideNavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  /// Etiqueta de sección (en mono) que se muestra encima de este destino.
  final String? section;

  const SideNavItem({required this.icon, required this.selectedIcon, required this.label, this.section});
}

/// Menú lateral del layout de escritorio. Sigue docs/DESIGN.md: plano, sin
/// indicador; el destino activo lleva el ícono en acento, la etiqueta en
/// blanco y un filo naranja a la izquierda.
class DesktopSideNav extends StatelessWidget {
  final List<SideNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const DesktopSideNav({super.key, required this.items, required this.selectedIndex, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: Breakpoints.sideNav,
      decoration: const BoxDecoration(
        color: AppTheme.background,
        border: Border(right: BorderSide(color: AppTheme.border)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 20),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 20),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: AppTheme.primary, borderRadius: AppTheme.corners),
                  child: const Icon(Icons.directions_run, size: 18, color: Colors.white),
                ),
                const SizedBox(width: 10),
                // Se achica si no entra en el ancho del menú (nunca desborda).
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('HybridPace', style: AppTheme.titleLarge, maxLines: 1),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < items.length; i++) ...[
            if (items[i].section != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
                child: Text(items[i].section!.toUpperCase(), style: AppTheme.labelLarge),
              ),
            _SideNavTile(item: items[i], selected: i == selectedIndex, onTap: () => onSelected(i)),
          ],
        ],
      ),
    );
  }
}

class _SideNavTile extends StatelessWidget {
  final SideNavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _SideNavTile({required this.item, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? AppTheme.surface : Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppTheme.corners),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: selected ? AppTheme.primary : Colors.transparent, width: 2)),
            ),
            child: Row(
              children: [
                Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 20,
                  color: selected ? AppTheme.primary : AppTheme.darkGrey,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.label,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.bodyMedium.copyWith(
                      color: selected ? AppTheme.white : AppTheme.grey,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
