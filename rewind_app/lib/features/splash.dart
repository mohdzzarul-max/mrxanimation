import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/widgets.dart';
import '../state.dart';

/// Brief branded launch. No artificial delay: routes as soon as the session check finishes.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});
  @override
  ConsumerState<SplashScreen> createState() => _SplashState();
}

class _SplashState extends ConsumerState<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 450))..forward();
  @override
  void initState() {
    super.initState();
    unawaited(_go());
  }

  Future<void> _go() async {
    try {
      await ref.read(authProvider.future);
    } catch (_) {}
    unawaited(ref.read(catalogueProvider.future).then((_) {}, onError: (_) {}));
    if (mounted) context.go('/home');
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: FadeTransition(opacity: CurvedAnimation(parent: _c, curve: Curves.easeOut), child: const Wordmark(size: 44)),
        ),
      );
}
