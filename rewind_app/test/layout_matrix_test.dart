import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rewind/app.dart';
import 'package:rewind/data/demo_repository.dart';
import 'package:rewind/features/common.dart';
import 'package:rewind/state.dart';

/// Acceptance: 360/412 logical widths, text scale 1.3 and 2.0, no overflow / exceptions on the primary tabs (ms + en).
void main() {
  for (final (w, h) in [(360.0, 740.0), (412.0, 892.0)]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      for (final lang in ['ms', 'en']) {
        testWidgets('tabs render cleanly at ${w.toInt()}w scale $scale $lang', (t) async {
          SharedPreferences.setMockInitialValues({'rewind.lang': lang});
          final prefs = await SharedPreferences.getInstance();
          t.view.physicalSize = Size(w, h);
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(() { t.view.reset(); t.platformDispatcher.clearTextScaleFactorTestValue(); });
          final prev = FlutterError.onError;
          FlutterError.onError = (d) { prev?.call(d); };
          addTearDown(() => FlutterError.onError = prev);
          await t.pumpWidget(ProviderScope(retry: (_, _) => null, overrides: [prefsProvider.overrideWithValue(prefs), repositoryProvider.overrideWithValue(DemoRepository(prefs))], child: const RewindApp()));
          for (var i = 0; i < 12; i++) { await t.pump(const Duration(milliseconds: 500)); }
          final labels = lang == 'ms' ? ['Kedai', 'Club', 'Akaun', 'Utama'] : ['Shop', 'Club', 'Account', 'Home'];
          for (final l in labels) {
            await t.tap(find.text(l).last);
            await t.pump(const Duration(seconds: 2));
            expect(t.takeException(), isNull, reason: 'tab $l');
          }
          // open a product detail from the Home tab (hero transition with the same product shown in several rails)
          for (var k = 0; k < 10 && find.byType(ProductCard).evaluate().isEmpty; k++) { await t.drag(find.byType(CustomScrollView).first, const Offset(0, -300), warnIfMissed: false); await t.pump(const Duration(milliseconds: 300)); }
          expect(find.byType(ProductCard), findsWidgets, reason: 'product cards reachable by scrolling');
          await t.pump(const Duration(seconds: 1));
          final ex = t.takeException();
          if (ex is FlutterError) { debugPrint(ex.toStringDeep().split('\n').take(30).join('\n')); }
          expect(ex, isNull, reason: 'home scrolled');
          await t.tap(find.byType(ProductCard).first, warnIfMissed: false);
          await t.pump(const Duration(seconds: 2));
          expect(t.takeException(), isNull, reason: 'detail');
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 2));
        });
      }
    }
  }
}
