import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'core/widgets.dart';
import 'router.dart';
import 'state.dart';

class RewindApp extends ConsumerWidget {
  const RewindApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final s = ref.watch(stringsProvider);
    return MaterialApp.router(
      title: 'REWIND',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeMode: ThemeMode.dark,
      darkTheme: buildTheme(),
      locale: Locale(lang),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('ms'), Locale('en')],
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        // Respect system text scale but cap at 2.0 so layouts stay usable.
        final scale = mq.textScaler.clamp(minScaleFactor: 1, maxScaleFactor: 2.0);
        return MediaQuery(
          data: mq.copyWith(textScaler: scale),
          child: Container(
            color: RW.ink,
            child: Column(children: [
              if (isDemoBuild)
                Container(color: RW.ink, padding: EdgeInsets.only(top: mq.padding.top), child: DemoBanner(s('demo.banner'))),
              Expanded(
                child: MediaQuery.removePadding(context: context, removeTop: isDemoBuild, child: child ?? const SizedBox()),
              ),
            ]),
          ),
        );
      },
    );
  }
}
