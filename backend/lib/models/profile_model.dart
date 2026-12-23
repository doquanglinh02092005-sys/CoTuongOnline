class ProfileModel {
  final String id;
  final String userId;
  final String displayName;
  final String? avatarUrl;
  final int elo;
  final int wins;
  final int losses;
  final int draws;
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
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'userId': userId,
      'displayName': displayName,
      'avatarUrl': avatarUrl,
      'elo': elo,
      'wins': wins,
      'losses': losses,
      'draws': draws,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }
}
