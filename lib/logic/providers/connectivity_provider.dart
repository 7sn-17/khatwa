import 'dart:io';

import 'package:khatwa/core/config/app_config.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'connectivity_provider.g.dart';

/// Whether this phone can reach the network — probed, not assumed.
///
/// The probe is a **DNS lookup of the backend's own host**: no HTTP request, no
/// payload, no package. That last part is deliberate — `connectivity_plus` is a
/// native plugin, and this feature reaches installed builds through an
/// OTA patch, so it may not change the app's native identity.
///
/// A DNS answer is also the question the member actually cares about: "can the
/// app reach anything?", not "is Wi-Fi switched on" (a captive portal has Wi-Fi
/// and no internet, which is the case a naive interface check gets wrong).
///
/// The state is `null` until the first probe: unknown is not offline, and the
/// app never claims offline from a guess.
@Riverpod(keepAlive: true)
class Connectivity extends _$Connectivity {
  /// How long one probe may take before the answer is "no".
  static const Duration probeTimeout = Duration(seconds: 4);

  @override
  bool? build() => null;

  /// Called when an action failed with a connection error: that is confirmed
  /// evidence of being offline, even before the next periodic probe.
  void markOffline() {
    state = false;
  }

  /// Called after any successful server read/write while the device was
  /// marked offline: the connection is back, so the saved-data marker can go
  /// immediately and the retry timer can stop.
  void markOnline() {
    if (state == false) state = true;
  }

  /// Probes once and stores the answer.
  ///
  /// Any failure — a timeout, an empty answer, a lookup error — is "offline",
  /// because from the member's side all three are the same thing; a missing
  /// configuration is *not*, since that is the app's problem and not the
  /// network's.
  Future<bool> probe() async {
    final host = Uri.tryParse(AppConfig.supabaseUrl)?.host ?? '';
    if (host.isEmpty) return true;

    bool online;
    try {
      final addresses = await InternetAddress.lookup(host)
          .timeout(probeTimeout);
      online = addresses.isNotEmpty;
    } on Object {
      online = false;
    }
    state = online;
    return online;
  }
}

/// Whether an offline reading is worth announcing.
///
/// Only a **transition** is news: the first probe that says offline (the member
/// opened the app with no connection) and a drop from online to offline.
/// offline is not re-announced on every resume, which would turn one honest
/// sentence into a nag.
bool shouldAnnounceOffline({required bool? previous, required bool online}) =>
    !online && previous != false;
