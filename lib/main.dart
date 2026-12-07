import 'package:material_ui/material_ui.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'data/supabase/supabase_service.dart';
import 'logic/services/firebase_bootstrap.dart';
import 'logic/services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // `.env` is copied from `.env.example` (see docs/SETUP.md) and gitignored.
  await dotenv.load(fileName: '.env');
  AppConfig.initialize();

  await FirebaseBootstrap.initialize();
  await SupabaseService.initialize();
  await NotificationService.instance.initialize();

  runApp(const ProviderScope(child: KhatwaApp()));
}
