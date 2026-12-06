// Opt-in: flutter test test/live_smoke_test.dart --dart-define=REWIND_MODE=live --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
// Read-only calls against the real backend as an anonymous guest. Creates no accounts or orders.
import 'package:flutter_test/flutter_test.dart';
import 'package:rewind/data/live_repository.dart';
import 'package:rewind/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const url = String.fromEnvironment('SUPABASE_URL');
  test('live guest: catalogue + config load; checkout disabled until owner configures', () async {
    SharedPreferences.setMockInitialValues({});
    final r = await LiveRepository.create();
    expect(r.isDemo, isFalse);
    expect(await r.products(), isA<List<Product>>());
    final c = await r.config();
    expect(c.isDemo, isFalse);
    expect(c.paymentsConfigured, isFalse);
    expect(c.shippingConfigured, isFalse);
    expect(c.rewardsEnabled, isFalse);
  }, skip: url.isEmpty ? 'needs --dart-define live settings' : null);
}
