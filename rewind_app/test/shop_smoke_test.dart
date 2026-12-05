import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rewind/core/theme.dart';
import 'package:rewind/data/demo_repository.dart';
import 'package:rewind/features/shop.dart';
import 'package:rewind/state.dart';

void main() {
  testWidgets('shop screen builds without exceptions', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.binding.setSurfaceSize(const Size(412, 892));
    await t.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [prefsProvider.overrideWithValue(prefs), repositoryProvider.overrideWithValue(DemoRepository(prefs))],
      child: MaterialApp(theme: buildTheme(), locale: const Locale('ms'), supportedLocales: const [Locale('ms')], localizationsDelegates: GlobalMaterialLocalizations.delegates, home: const Scaffold(body: ShopScreen())),
    ));
    await t.pump(const Duration(seconds: 2));
    expect(t.takeException(), isNull);
    expect(find.byType(TextField), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
