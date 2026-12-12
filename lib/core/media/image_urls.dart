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

  /// The single canonical **square** transform: the member avatar and the
  /// group tile are both square, so both ask ImageKit for a square.
  ///
  /// This is the whole fix for the group picture that "looked zoomed in": the
  /// tile used to request the wide `cover` crop (1200×600) and then let
  /// `BoxFit.cover` squeeze that 2:1 image into a 1:1 box, which crops the
  /// middle **half** of the photo a second time. Asking for a square makes the
  /// tile behave exactly like the profile avatar — one crop, at the size the
  /// screen draws.
  static String? tile(String? url, {bool face = true}) =>
      sized(url, width: avatarSize, height: avatarSize, face: face);

  /// The single canonical avatar URL (square, face-aware, 240 px).
  ///
  /// 240 px covers every tile the app draws (the largest is a 78 px avatar and
  /// a 66 px group tile, so 3× is inside it), which is why one size serves
  /// both.
  static String? avatar(String? url) => tile(url);
}
