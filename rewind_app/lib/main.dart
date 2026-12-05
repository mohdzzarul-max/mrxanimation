import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'data/demo_repository.dart';
import 'data/live_repository.dart';
import 'data/repository.dart';
import 'state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Space Grotesk', 'Manrope'], await rootBundle.loadString('assets/licenses/OFL.txt'));
  });
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final prefs = await SharedPreferences.getInstance();
  final Repository repo;
  try {
    repo = isDemoBuild ? DemoRepository(prefs) : await LiveRepository.create();
  } catch (_) {
    runApp(const _MissingConfigApp());
    return;
  }
  runApp(ProviderScope(
    retry: (_, _) => null,
    overrides: [prefsProvider.overrideWithValue(prefs), repositoryProvider.overrideWithValue(repo)],
    child: const RewindApp(),
  ));
}

/// Shown only in a live build compiled without Supabase settings (never a silent demo fallback).
class _MissingConfigApp extends StatelessWidget {
  const _MissingConfigApp();
  @override
  Widget build(BuildContext context) => const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: Color(0xFF141413),
          body: Center(child: Padding(padding: EdgeInsets.all(32), child: Text('REWIND is not configured.\nBuild with SUPABASE_URL and SUPABASE_ANON_KEY.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFEAE1CD), fontSize: 16)))),
        ),
      );
}
