import 'package:freezed_annotation/freezed_annotation.dart';

part 'profile.freezed.dart';
part 'profile.g.dart';

/// A user's profile (maps the `profiles` table, PRD §14.1).
@freezed
abstract class Profile with _$Profile {
  /// Creates a profile.
  const factory Profile({
    required String id,
    required String displayName,
    String? avatarUrl,
    @Default(0) int totalPointsLifetime,
  }) = _Profile;

  /// Decodes a `profiles` row.
  factory Profile.fromJson(Map<String, Object?> json) =>
      _$ProfileFromJson(json);
}
