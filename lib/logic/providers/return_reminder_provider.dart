import 'package:khatwa/logic/services/return_reminder_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'return_reminder_provider.g.dart';

/// The device-local «تذكير بالعودة» scheduler.
@Riverpod(keepAlive: true)
ReturnReminderService returnReminderService(Ref ref) => ReturnReminderService();
