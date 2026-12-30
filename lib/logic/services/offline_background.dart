import 'dart:ui';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:khatwa/core/config/app_config.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:khatwa/logic/services/offline_sync_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WorkManager task id for the periodic background sync while actions wait.
const String offlineSyncTask = 'khatwa.offline.sync';
const String offlineSyncUniqueName = 'khatwa-offline-sync';

/// Runs from WorkManager even when the app is closed. Fail-soft: the periodic
/// task retries on its next slot, and opening the app always syncs as well.
@pragma('vm:entry-point')
Future<bool> runOfflineSyncBackgroundTask() async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    await dotenv.load();
    AppConfig.initialize();
    await SupabaseService.initialize();
    final prefs = await SharedPreferences.getInstance();
    final engine = OfflineSyncEngine(prefs);
    await engine.syncNow();
    return true;
  } on Object {
    // Retry next periodic slot / next app open.
    return true;
  }
}
