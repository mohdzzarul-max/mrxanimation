import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin/admin_api.dart';
import 'admin/admin_app.dart';
import 'state.dart';

/// Admin web entrypoint:  flutter build web -t lib/admin_main.dart -o build/admin --dart-define=REWIND_MODE=demo|live
/// Live mode needs SUPABASE_URL + SUPABASE_ANON_KEY (public key). The service-role key is NEVER used here.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final AdminApi api;
  if (isDemoBuild) {
    api = DemoAdminApi();
  } else {
    await Supabase.initialize(url: const String.fromEnvironment('SUPABASE_URL'), publishableKey: const String.fromEnvironment('SUPABASE_ANON_KEY'));
    api = LiveAdminApi();
  }
  runApp(ProviderScope(overrides: [adminApiProvider.overrideWithValue(api)], child: const AdminApp()));
}
