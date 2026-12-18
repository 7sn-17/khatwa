import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:khatwa/features/prayer/data/adhan_voices.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The member's own adhan recordings: an MP3 picked from the phone or a voice
/// recorded inside the app. Every file lives only in the app's private storage
/// on this device — nothing is ever uploaded.
class CustomAdhanLibrary extends ChangeNotifier {
  CustomAdhanLibrary({SharedPreferences? prefs, MethodChannel? channel})
    : _prefs = prefs,
      _channel = channel ?? const MethodChannel('khatwa/adhan_custom');

  static const String storageKey = 'khatwa.prayer.custom_voices.v1';
  static const int maxRecordingSeconds = 120;

  final SharedPreferences? _prefs;
  final MethodChannel _channel;
  final List<AdhanVoice> _voices = <AdhanVoice>[];
  bool _loaded = false;

  bool get loaded => _loaded;
  List<AdhanVoice> get voices => List<AdhanVoice>.unmodifiable(_voices);

  Future<SharedPreferences> _preferences() async =>
      _prefs ?? await SharedPreferences.getInstance();

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await _preferences();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) {
        setCustomAdhanVoices(const <AdhanVoice>[]);
        notifyListeners();
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      _voices
        ..clear()
        ..addAll(
          decoded
              .whereType<Map>()
              .map((entry) {
                final map = Map<String, dynamic>.from(entry);
                final path = (map['path'] ?? '').toString();
                final id = (map['id'] ?? '').toString();
                final name = (map['name'] ?? 'صوت خاص').toString();
                final kind = (map['kind'] ?? 'mp3').toString();
                return AdhanVoice(
                  id: id,
                  arabicName: name,
                  fileName: path.split('/').last,
                  mirrors: const <String>[],
                  isCustom: true,
                  localPath: path,
                  credit: kind == 'recording' ? 'تسجيل خاص' : 'ملف خاص',
                  license: 'على جهازك فقط',
                );
              })
              .where((v) => v.id.isNotEmpty),
        );
      _publish();
    } on Object {
      // A corrupt metadata blob must never hide the built-in voices.
      _voices.clear();
      _publish();
    }
  }

  void _publish() {
    setCustomAdhanVoices(_voices);
    notifyListeners();
  }

  /// Opens Android's document picker for an MP3 and copies it into private
  /// storage. Returns the private path and a suggested name, or null on cancel.
  Future<({String path, String name})?> pickMp3() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>('pickMp3');
      final path = (result?['path'] ?? '').toString();
      if (path.isEmpty) return null;
      final name = (result?['name'] ?? '').toString();
      return (path: path, name: name.isEmpty ? 'ملف خاص' : name);
    } on Object {
      return null;
    }
  }

  Future<bool> hasMicPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasMicPermission') ?? false;
    } on Object {
      return false;
    }
  }

  Future<bool> requestMicPermission() async {
    try {
      return await _channel.invokeMethod<bool>('requestMicPermission') ?? false;
    } on Object {
      return false;
    }
  }

  Future<bool> startRecording() async {
    try {
      return await _channel.invokeMethod<bool>('startRecording') ?? false;
    } on Object {
      return false;
    }
  }

  Future<bool> pauseRecording() async {
    try {
      return await _channel.invokeMethod<bool>('pauseRecording') ?? false;
    } on Object {
      return false;
    }
  }

  Future<bool> resumeRecording() async {
    try {
      return await _channel.invokeMethod<bool>('resumeRecording') ?? false;
    } on Object {
      return false;
    }
  }

  Future<({String path, int durationMs})?> stopRecording() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'stopRecording',
      );
      final path = (result?['path'] ?? '').toString();
      if (path.isEmpty) return null;
      final duration = (result?['durationMs'] as num?)?.toInt() ?? 0;
      return (path: path, durationMs: duration);
    } on Object {
      return null;
    }
  }

  Future<void> cancelRecording() async {
    try {
      await _channel.invokeMethod<void>('cancelRecording');
    } on Object {
      // Fail-soft.
    }
  }

  /// Registers an already-copied/recorded file with a member-chosen name.
  Future<AdhanVoice?> addVoice({
    required String path,
    required String name,
    required bool recording,
  }) async {
    final trimmed = name.trim();
    if (path.isEmpty || trimmed.isEmpty) return null;
    final id = 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final voice = AdhanVoice(
      id: id,
      arabicName: trimmed,
      fileName: path.split('/').last,
      mirrors: const <String>[],
      isCustom: true,
      localPath: path,
      credit: recording ? 'تسجيل خاص' : 'ملف خاص',
      license: 'على جهازك فقط',
    );
    _voices.add(voice);
    _publish();
    await _save();
    return voice;
  }

  Future<void> removeVoice(String id) async {
    final index = _voices.indexWhere((v) => v.id == id);
    if (index < 0) return;
    final voice = _voices.removeAt(index);
    _publish();
    await _save();
    try {
      final path = voice.localPath;
      if (path != null) {
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
      }
    } on Object {
      // The metadata is gone; an orphan file is harmless.
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await _preferences();
      final encoded = jsonEncode(<Map<String, Object?>>[
        for (final voice in _voices)
          <String, Object?>{
            'id': voice.id,
            'name': voice.arabicName,
            'path': voice.localPath,
            'kind': voice.credit == 'تسجيل خاص' ? 'recording' : 'mp3',
          },
      ]);
      await prefs.setString(storageKey, encoded);
    } on Object {
      // The in-memory list still works for this session.
    }
  }

  static bool fileAvailable(AdhanVoice voice) {
    if (!voice.isCustom) return true;
    final path = voice.localPath;
    if (path == null) return false;
    try {
      final file = File(path);
      return file.existsSync() && file.lengthSync() > 0;
    } on Object {
      return false;
    }
  }

  /// The safe assignments after removing a voice: an assigned slot falls back
  /// to the built-in default, never to a deleted or missing file.
  static ({String fajrVoiceId, String adhanVoiceId}) fallbackAfterRemoving({
    required String removedId,
    required String fajrVoiceId,
    required String adhanVoiceId,
  }) => (
    fajrVoiceId: fajrVoiceId == removedId ? 'fajr' : fajrVoiceId,
    adhanVoiceId: adhanVoiceId == removedId ? 'makkah' : adhanVoiceId,
  );

  /// Loads the custom list for a non-Riverpod background pass (timezone/travel)
  /// from the same SharedPreferences the UI writes.
  static Future<void> loadForBackground(SharedPreferences prefs) async {
    final library = CustomAdhanLibrary(prefs: prefs);
    await library.load();
  }
}
