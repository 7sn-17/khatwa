import 'dart:async';

import 'package:flutter/services.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/services.dart';

/// Real compass stream backed by the app's native Android channel.
///
/// The native side reads the rotation-vector sensor, applies the magnetic
/// declination (GeomagneticField, WMM) for the current coordinates so the
/// heading is clockwise from **true north**, and reports a rough accuracy for
/// the calibration hint. This Dart side smooths the heading with a circular
/// exponential moving average. With no sensor the native side emits `null`
/// and the Qibla screen shows the fixed bearing honestly.
class NativeCompassService implements CompassService {
  static const EventChannel _events = EventChannel('khatwa/compass');

  final StreamController<double?> _headings =
      StreamController<double?>.broadcast();
  final StreamController<double> _accuracy =
      StreamController<double>.broadcast();
  StreamSubscription<dynamic>? _subscription;
  bool _hasReading = false;
  double _smoothed = 0;

  void _ensureStarted() {
    if (_subscription != null) return;
    try {
      _subscription = _events.receiveBroadcastStream().listen(
        _onEvent,
        onError: (Object _) {
          _headings.add(null);
          _accuracy.add(0);
        },
        cancelOnError: false,
      );
    } on Object {
      _headings.add(null);
      _accuracy.add(0);
    }
  }

  void _onEvent(dynamic event) {
    if (event == null) {
      _hasReading = false;
      _headings.add(null);
      _accuracy.add(0);
      return;
    }
    if (event is Map) {
      final raw = event['heading'];
      final acc = event['accuracy'];
      if (raw is! num) {
        _hasReading = false;
        _headings.add(null);
        _accuracy.add(0);
        return;
      }
      final heading = raw.toDouble();
      if (!_hasReading) {
        _smoothed = heading;
        _hasReading = true;
      } else {
        final delta = ((heading - _smoothed + 540) % 360) - 180;
        _smoothed = (_smoothed + 0.2 * delta + 360) % 360;
      }
      _headings.add(_smoothed);
      _accuracy.add(acc is num ? acc.toDouble() : 0);
    }
  }

  @override
  Stream<double?> get headingDegrees {
    _ensureStarted();
    return _headings.stream;
  }

  @override
  Stream<double> get accuracyDegrees {
    _ensureStarted();
    return _accuracy.stream;
  }

  @override
  Future<void> setLocation(double latitude, double longitude) =>
      PrayerDevice.setCompassLocation(latitude, longitude);

  @override
  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    await _headings.close();
    await _accuracy.close();
  }
}
