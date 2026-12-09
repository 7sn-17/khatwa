import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/data/services/imagekit_service.dart';

/// Uploads images client-side, signed by the `imagekit-auth` function.
final Provider<ImageKitService> imageKitServiceProvider =
    Provider<ImageKitService>((ref) => const ImageKitService());
