/// Pure URL helpers for ImageKit-served images.
///
/// Stored URLs stay untouched in the database; the display size is applied at
/// render time so avatars have one canonical, small, face-cropped URL that the
/// disk cache can reuse everywhere.
class ImageUrls {
  ImageUrls._();

  /// The avatar size requested from ImageKit (2× the largest rendered avatar).
  static const int avatarSize = 240;

  /// Adds ImageKit transformations to [url] when it is served by ImageKit.
  static String? sized(
    String? url, {
    required int width,
    int? height,
    bool face = false,
  }) {
    final value = url?.trim();
    if (value == null || value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.host.contains('ik.imagekit.io')) return value;
    final transforms = <String>[
      'w-$width',
      if (height != null) 'h-$height',
      if (face) 'fo-auto',
      'q-80',
      'f-auto',
    ];
    return uri
        .replace(
          queryParameters: <String, String>{
            ...uri.queryParameters,
            'tr': transforms.join(','),
          },
        )
        .toString();
  }

  /// The single canonical avatar URL (square, face-aware, 240 px).
  static String? avatar(String? url) =>
      sized(url, width: avatarSize, height: avatarSize, face: true);

  /// The canonical group-cover URL (wide, high quality).
  static String? cover(String? url) => sized(url, width: 1200, height: 600);
}
