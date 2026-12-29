class ProfileModel {
  /// Picture shown for every account without an uploaded one (MC-52).
  static const String defaultAvatarUrl = '/avatars/default.svg';

  final String id;
  final String userId;
  final String displayName;
  final String? avatarUrl;
  final int elo;
  final int wins;
  final int losses;
  final int draws;
  final String? phone;

  /// Formatted as yyyy-MM-dd.
  final String? birthDate;
  final String? gender;
  final DateTime updatedAt;

  const ProfileModel({
    required this.id,
    required this.userId,
    required this.displayName,
    required this.updatedAt,
    this.avatarUrl,
    this.elo = 1200,
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
    this.phone,
    this.birthDate,
    this.gender,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'userId': userId,
      'displayName': displayName,
      'avatarUrl': avatarUrl ?? defaultAvatarUrl,
      'elo': elo,
      'wins': wins,
      'losses': losses,
      'draws': draws,
      'phone': phone,
      'birthDate': birthDate,
      'gender': gender,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }
}
