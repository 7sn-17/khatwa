import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:khatwa/data/supabase/supabase_service.dart';

/// The ImageKit upload result we keep.
class ImageKitUpload {
  /// Creates an upload result.
  const ImageKitUpload({
    required this.url,
    required this.thumbnailUrl,
    required this.fileId,
    required this.name,
  });

  /// The original file URL (store this one).
  final String url;

  /// ImageKit's generated thumbnail URL.
  final String thumbnailUrl;

  /// ImageKit file id (useful for later deletion).
  final String fileId;

  /// Stored file name.
  final String name;
}

/// A readable upload failure.
class ImageKitException implements Exception {
  /// Creates the failure.
  const ImageKitException(this.reason);

  /// A stable, non-technical reason code.
  final String reason;

  @override
  String toString() => 'ImageKitException($reason)';
}

/// Client-side uploads to ImageKit.
///
/// The private key never reaches the device: this asks the `imagekit-auth`
/// Edge Function for a short-lived signature, then posts the file straight to
/// ImageKit. Only the data layer touches Supabase.
class ImageKitService {
  /// Creates the service.
  const ImageKitService();

  static const String _uploadUrl =
      'https://upload.imagekit.io/api/v1/files/upload';

  /// Uploads one image and returns its URL.
  ///
  /// The destination folder is chosen by the server (one per user), so it
  /// cannot be redirected from the client.
  Future<ImageKitUpload> upload({
    required List<int> bytes,
    required String fileName,
  }) async {
    final auth = await _signature();
    final request = http.MultipartRequest('POST', Uri.parse(_uploadUrl))
      ..fields.addAll(<String, String>{
        'publicKey': auth.publicKey,
        'signature': auth.signature,
        'expire': '${auth.expire}',
        'token': auth.token,
        'fileName': fileName,
        'folder': auth.folder,
        'useUniqueFileName': 'true',
      })
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );

    final response = await request.send().timeout(const Duration(seconds: 60));
    final body = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ImageKitException('upload_${response.statusCode}');
    }

    final decoded = jsonDecode(body);
    if (decoded is! Map) throw const ImageKitException('upload_bad_response');
    final json = decoded.cast<String, Object?>();
    final url = json['url'] as String?;
    if (url == null || url.isEmpty) {
      throw const ImageKitException('upload_no_url');
    }
    return ImageKitUpload(
      url: url,
      thumbnailUrl: (json['thumbnailUrl'] as String?) ?? url,
      fileId: (json['fileId'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
    );
  }

  Future<_Signature> _signature() async {
    final response = await SupabaseService.client.functions
        .invoke('imagekit-auth')
        .timeout(const Duration(seconds: 20));
    if (response.status != 200) {
      throw const ImageKitException('signature_failed');
    }
    final data = response.data;
    if (data is! Map) throw const ImageKitException('signature_failed');
    final map = data.cast<String, Object?>();
    final token = map['token'] as String?;
    final signature = map['signature'] as String?;
    final publicKey = map['publicKey'] as String?;
    final expire = map['expire'];
    if (token == null || signature == null || publicKey == null) {
      throw const ImageKitException('signature_failed');
    }
    return _Signature(
      token: token,
      signature: signature,
      expire: expire is int ? expire : int.tryParse('$expire') ?? 0,
      publicKey: publicKey,
      folder: (map['folder'] as String?) ?? '/khatwa',
    );
  }
}

class _Signature {
  const _Signature({
    required this.token,
    required this.signature,
    required this.expire,
    required this.publicKey,
    required this.folder,
  });

  final String token;
  final String signature;
  final int expire;
  final String publicKey;
  final String folder;
}
