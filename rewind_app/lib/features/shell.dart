import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import '../core/widgets.dart';
import '../state.dart';

class AppShell extends ConsumerWidget {
  final StatefulNavigationShell shell;
  const AppShell({super.key, required this.shell});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final items = [
      (Icons.home_outlined, Icons.home, s('nav.home')),
      (Icons.storefront_outlined, Icons.storefront, s('nav.shop')),
      (Icons.badge_outlined, Icons.badge, s('nav.club')),
      (Icons.person_outline, Icons.person, s('nav.account')),
    ];
    return PopScope(
      canPop: shell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.goBranch(0);
      },
      child: Scaffold(
        body: SafeArea(bottom: false, child: shell),
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(color: RW.ink, border: Border(top: BorderSide(color: RW.divider))),
          child: SafeArea(
            top: false,
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _NavItem(
                    icon: shell.currentIndex == i ? items[i].$2 : items[i].$1,
                    label: items[i].$3,
                    selected: shell.currentIndex == i,
                    onTap: () {
                      if (shell.currentIndex != i) tick();
                      shell.goBranch(i, initialLocation: i == shell.currentIndex);
                    },
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({required this.icon, required this.label, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              AnimatedContainer(
                duration: motion(context, 200),
                width: selected ? 22 : 0,
                height: 2,
                margin: const EdgeInsets.only(bottom: 6),
                color: RW.accent,
              ),
              Icon(icon, size: 22, color: selected ? RW.paper : RW.muted),
              const SizedBox(height: 3),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: RW.body, fontSize: 11.5, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: selected ? RW.paper : RW.muted)),
              const SizedBox(height: 6),
            ]),
          ),
        ),
      );
}

// ignore: unused_element
void _lock() => SystemChrome.setPreferredOrientations(DeviceOrientation.values);
