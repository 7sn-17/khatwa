import 'package:geolocator/geolocator.dart';
import 'package:khatwa/features/prayer/data/cities.dart';
import 'package:khatwa/features/prayer/data/services.dart';

/// Real GPS + permission flow over `geolocator`.
///
/// * The permission is checked/requested only when the member asks for it
///   (the prayer section's rationale dialog or the location screen).
/// * Exact coordinates feed the calculation; the display label is resolved
///   on-device from the bundled city list ([nearestCity]), so coordinates
///   never leave the phone.
/// * A denied permission, a disabled location service or a timeout returns
///   `null`, and the caller falls back to the manual city search.
class RepoLocationService implements LocationService {
  const RepoLocationService({this.timeout = const Duration(seconds: 15)});

  final Duration timeout;

  @override
  Future<bool> hasPermission() async {
    try {
      final permission = await Geolocator.checkPermission();
      return permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        return true;
      }
      if (permission == LocationPermission.deniedForever) return false;
      final result = await Geolocator.requestPermission();
      return result == LocationPermission.whileInUse ||
          result == LocationPermission.always;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> hasBackgroundPermission() async {
    try {
      return await Geolocator.checkPermission() == LocationPermission.always;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> openAppSettings() async {
    try {
      await Geolocator.openAppSettings();
    } on Object {
      // Fail-soft: the member can still use the manual city search.
    }
  }

  @override
  Future<({double latitude, double longitude, String? label})?>
  currentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      if (!await hasPermission()) return null;
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeout,
        ),
      );
      final nearest = nearestCity(position.latitude, position.longitude);
      return (
        latitude: position.latitude,
        longitude: position.longitude,
        label: nearest.displayName,
      );
    } on Object {
      return null;
    }
  }
}
