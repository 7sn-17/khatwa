import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('khatwa_custom_voice_');
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    try {
      temp.deleteSync(recursive: true);
    } on Object {
      // Best-effort.
    }
    setCustomAdhanVoices(const <AdhanVoice>[]);
  });

  test(
    'custom voice is registered, persisted, and available locally',
    () async {
      final file = File('${temp.path}/my_adhan.mp3')
        ..writeAsBytesSync([1, 2, 3]);
      final prefs = await SharedPreferences.getInstance();
      final library = CustomAdhanLibrary(prefs: prefs);
      await library.load();
      final voice = await library.addVoice(
        path: file.path,
        name: 'أذان بيتي',
        recording: false,
      );
      expect(voice, isNotNull);
      expect(voice!.isCustom, isTrue);
      expect(voiceByIdOrNull(voice.id)?.arabicName, 'أذان بيتي');
      expect(CustomAdhanLibrary.fileAvailable(voice), isTrue);
      final store = AdhanVoiceStore(directoryProvider: () async => temp);
      final downloaded = await store.downloadedFile(voice.id);
      expect(downloaded?.path, file.path);

      // A fresh library reads the same metadata after an app restart.
      final reloaded = CustomAdhanLibrary(prefs: prefs);
      await reloaded.load();
      expect(reloaded.voices.single.id, voice.id);
      expect(reloaded.voices.single.arabicName, 'أذان بيتي');
    },
  );

  test(
    'a missing custom file falls back safely and deletion falls back',
    () async {
      final file = File('${temp.path}/gone.mp3')..writeAsBytesSync([1, 2, 3]);
      final prefs = await SharedPreferences.getInstance();
      final library = CustomAdhanLibrary(prefs: prefs);
      final voice = await library.addVoice(
        path: file.path,
        name: 'مفقود',
        recording: true,
      );
      file.deleteSync();
      expect(CustomAdhanLibrary.fileAvailable(voice!), isFalse);
      final store = AdhanVoiceStore(directoryProvider: () async => temp);
      expect(await store.downloadedFile(voice.id), isNull);

      final fallback = CustomAdhanLibrary.fallbackAfterRemoving(
        removedId: voice.id,
        fajrVoiceId: voice.id,
        adhanVoiceId: 'makkah',
      );
      expect(fallback.fajrVoiceId, 'fajr');
      expect(fallback.adhanVoiceId, 'makkah');
      final other = CustomAdhanLibrary.fallbackAfterRemoving(
        removedId: voice.id,
        fajrVoiceId: 'fajr',
        adhanVoiceId: voice.id,
      );
      expect(other.adhanVoiceId, 'makkah');

      await library.removeVoice(voice.id);
      expect(voiceByIdOrNull(voice.id), isNull);
    },
  );

  test('built-in voices can be assigned to Fajr and general separately', () {
    final s = PrayerSettings(fajrVoiceId: 'doha_fajr', adhanVoiceId: 'fes');
    expect(s.fajrVoiceId, isNot(s.adhanVoiceId));
    expect(voiceById('doha_fajr').isFajrSpecial, isTrue);
    expect(voiceById('fes').isFajrSpecial, isFalse);
  });
}
