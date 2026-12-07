import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/app.dart';
import 'package:khatwa/core/config/app_config.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:khatwa/logic/services/firebase_bootstrap.dart';
import 'package:khatwa/logic/services/notification_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Application entry point.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // `.env` is copied from `.env.example` (see docs/SETUP.md) and gitignored.
  await dotenv.load();
  AppConfig.initialize();

  final preferences = await SharedPreferences.getInstance();

  await FirebaseBootstrap.initialize();
  await SupabaseService.initialize();
  await NotificationService.instance.initialize();

  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
      child: const KhatwaApp(),
    ),
  );
}
