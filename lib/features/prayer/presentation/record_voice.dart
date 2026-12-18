import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/application/prayer_providers.dart';
import 'package:khatwa/features/prayer/data/custom_voice_store.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Records the member's own adhan inside the app. The microphone permission is
/// explained first, the recording is limited to
/// `CustomAdhanLibrary.maxRecordingSeconds`, and the
/// file never leaves private app storage.
class CustomAdhanRecordingScreen extends ConsumerStatefulWidget {
  const CustomAdhanRecordingScreen({required this.controller, super.key});
  final PrayerController controller;

  @override
  ConsumerState<CustomAdhanRecordingScreen> createState() =>
      _CustomAdhanRecordingScreenState();
}

enum _RecordPhase { idle, recording, paused, stopped }

class _CustomAdhanRecordingScreenState
    extends ConsumerState<CustomAdhanRecordingScreen> {
  _RecordPhase _phase = _RecordPhase.idle;
  bool _starting = false;
  bool _previewing = false;
  bool _explained = false;
  String? _path;
  String? _error;
  int _elapsedSeconds = 0;
  Timer? _timer;
  final TextEditingController _name = TextEditingController(text: 'تسجيلي');
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _explainPermission());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    unawaited(widget.controller.player.stop());
    final path = _path;
    if (!_saved && path != null) {
      try {
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
      } on Object {
        // A leftover temporary recording is harmless.
      }
    }
    super.dispose();
  }

  Future<void> _explainPermission() async {
    if (_explained || !mounted) return;
    _explained = true;
    final library = ref.read(customAdhanLibraryProvider);
    if (await library.hasMicPermission()) return;
    if (!mounted) return;
    final ok = await showKhatwaDialog<bool>(
      context,
      barrierDismissible: false,
      builder: (dialogContext) => KhatwaDialogCard(
        icon: LucideIcons.mic,
        title: 'تسجيل أذان بصوتك',
        subtitle:
            'نحتاج إذن الميكروفون لتسجيل الأذان. يُحفظ التسجيل على جهازك فقط '
            'ولا يُرسل إلى أي جهة، ومدته القصوى دقيقتان.',
        child: KhatwaDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              KhatwaButton(
                label: 'السماح بالميكروفون',
                icon: LucideIcons.mic,
                expand: true,
                onPressed: () => Navigator.of(dialogContext).pop(true),
              ),
              const SizedBox(height: 10),
              KhatwaButton(
                label: 'ليس الآن',
                kind: KhatwaButtonKind.ghost,
                expand: true,
                onPressed: () => Navigator.of(dialogContext).pop(false),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted) {
      setState(() => _error = 'يلزم السماح بالميكروفون للتسجيل.');
      return;
    }
    final granted = await library.requestMicPermission();
    if (!mounted) return;
    if (!granted) {
      setState(
        () => _error =
            'لم يُسمح بالميكروفون — يمكنك اختيار ملف MP3 بدلاً من التسجيل.',
      );
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_phase == _RecordPhase.recording) {
        setState(() => _elapsedSeconds++);
        if (_elapsedSeconds >= CustomAdhanLibrary.maxRecordingSeconds) {
          unawaited(_stop());
        }
      }
    });
  }

  Future<void> _record() async {
    if (_starting) return;
    _starting = true;
    final library = ref.read(customAdhanLibraryProvider);
    if (!await library.hasMicPermission()) {
      final granted = await library.requestMicPermission();
      if (!granted) {
        if (mounted) {
          setState(() => _error = 'يلزم السماح بالميكروفون للتسجيل.');
          _starting = false;
        }
        return;
      }
    }
    if (!mounted) return;
    if (_previewing) {
      await widget.controller.player.stop();
      _previewing = false;
    }
    final ok = await library.startRecording();
    if (!mounted) return;
    _starting = false;
    if (!ok) {
      setState(() => _error = 'تعذّر بدء التسجيل — جرّب مرة أخرى.');
      return;
    }
    setState(() {
      _phase = _RecordPhase.recording;
      _elapsedSeconds = 0;
      _error = null;
    });
    _startTimer();
  }

  Future<void> _pause() async {
    if (_phase != _RecordPhase.recording) return;
    final library = ref.read(customAdhanLibraryProvider);
    if (await library.pauseRecording()) {
      _timer?.cancel();
      if (mounted) setState(() => _phase = _RecordPhase.paused);
    }
  }

  Future<void> _resume() async {
    if (_phase != _RecordPhase.paused) return;
    final library = ref.read(customAdhanLibraryProvider);
    if (await library.resumeRecording()) {
      if (mounted) setState(() => _phase = _RecordPhase.recording);
      _startTimer();
    }
  }

  Future<void> _stop() async {
    if (_phase != _RecordPhase.recording && _phase != _RecordPhase.paused) {
      return;
    }
    _timer?.cancel();
    final library = ref.read(customAdhanLibraryProvider);
    final result = await library.stopRecording();
    if (!mounted) return;
    if (result == null) {
      setState(() {
        _phase = _RecordPhase.idle;
        _error = 'لم يُسجَّل شيء — جرّب مرة أخرى.';
      });
      return;
    }
    setState(() {
      _path = result.path;
      _phase = _RecordPhase.stopped;
      _error = null;
    });
  }

  Future<void> _preview() async {
    final path = _path;
    if (path == null) return;
    if (_previewing) {
      await widget.controller.player.stop();
      if (mounted) setState(() => _previewing = false);
      return;
    }
    setState(() => _previewing = true);
    await widget.controller.player.playPreviewFile(
      path,
      widget.controller.settings.adhanVolume,
    );
    if (mounted) setState(() => _previewing = false);
  }

  Future<void> _rerecord() async {
    final old = _path;
    if (old != null) {
      try {
        final file = File(old);
        if (file.existsSync()) file.deleteSync();
      } on Object {
        // Ignore a leftover file.
      }
    }
    setState(() {
      _path = null;
      _phase = _RecordPhase.idle;
      _elapsedSeconds = 0;
      _error = null;
    });
    await _record();
  }

  Future<void> _save() async {
    final path = _path;
    final name = _name.text.trim();
    if (path == null) return;
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسماً لهذا الصوت.');
      return;
    }
    final library = ref.read(customAdhanLibraryProvider);
    final voice = await library.addVoice(
      path: path,
      name: name,
      recording: true,
    );
    if (voice == null) {
      setState(() => _error = 'تعذّر حفظ التسجيل.');
      return;
    }
    _saved = true;
    await widget.controller.rescheduleNow();
    if (!mounted) return;
    Navigator.of(context).maybePop(voice);
  }

  String get _elapsedLabel {
    final m = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final remaining = CustomAdhanLibrary.maxRecordingSeconds - _elapsedSeconds;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowRight),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'تسجيل صوت الأذان',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Icon(
                    _phase == _RecordPhase.recording
                        ? LucideIcons.mic
                        : LucideIcons.audioLines,
                    size: 42,
                    color: tok.pri,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _phase == _RecordPhase.recording
                        ? 'جارٍ التسجيل…'
                        : _phase == _RecordPhase.paused
                        ? 'التسجيل متوقف مؤقتاً'
                        : _phase == _RecordPhase.stopped
                        ? 'جاهز للمعاينة'
                        : 'اضغط لبدء التسجيل',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$_elapsedLabel · المتبقي '
                    '${remaining < 0 ? 0 : remaining} ثانية',
                    style: TextStyle(
                      color: tok.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: tok.danger, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (_phase == _RecordPhase.idle)
                    FilledButton.icon(
                      key: const ValueKey('start_recording'),
                      onPressed: _starting ? null : _record,
                      icon: const Icon(LucideIcons.mic, size: 19),
                      label: const Text('بدء التسجيل'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                    )
                  else if (_phase == _RecordPhase.recording ||
                      _phase == _RecordPhase.paused)
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _phase == _RecordPhase.recording
                                ? _pause
                                : _resume,
                            icon: Icon(
                              _phase == _RecordPhase.recording
                                  ? LucideIcons.pause
                                  : LucideIcons.play,
                              size: 19,
                            ),
                            label: Text(
                              _phase == _RecordPhase.recording
                                  ? 'إيقاف مؤقت'
                                  : 'متابعة',
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            key: const ValueKey('stop_recording'),
                            onPressed: _stop,
                            icon: const Icon(LucideIcons.square, size: 18),
                            label: const Text('إنهاء'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                            ),
                          ),
                        ),
                      ],
                    )
                  else ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey('preview_recording'),
                            onPressed: _preview,
                            icon: Icon(
                              _previewing
                                  ? LucideIcons.pause
                                  : LucideIcons.play,
                              size: 19,
                            ),
                            label: Text(_previewing ? 'إيقاف' : 'معاينة'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _rerecord,
                            icon: const Icon(LucideIcons.rotateCcw, size: 19),
                            label: const Text('إعادة التسجيل'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _name,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: 'اسم الصوت',
                        prefixIcon: const Icon(LucideIcons.tag),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const ValueKey('save_recording'),
                      onPressed: _save,
                      icon: const Icon(LucideIcons.check, size: 19),
                      label: const Text('حفظ الصوت'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'التسجيل يُحفظ على جهازك فقط ولا يُرفع إلى أي خدمة. '
            'يمكنك تعيينه للفجر أو لبقية الصلوات أو لهما معاً من قائمة '
            'الأصوات.',
            style: TextStyle(fontSize: 13, color: tok.muted),
          ),
        ],
      ),
    );
  }
}
