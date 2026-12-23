class RefreshTokenModel {
  final String id;
  final String userId;
  final String tokenHash;
  final String? deviceInfo;
  final DateTime expiresAt;
  final DateTime? revokedAt;
  final DateTime createdAt;

  const RefreshTokenModel({
    required this.id,
    required this.userId,
    required this.tokenHash,
    required this.expiresAt,
    required this.createdAt,
    this.deviceInfo,
    this.revokedAt,
  });

  bool get isRevoked => revokedAt != null;

  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now.toUtc());

  RefreshTokenModel copyWith({
    DateTime? revokedAt,
  }) {
    return RefreshTokenModel(
      id: id,
      userId: userId,
      tokenHash: tokenHash,
      deviceInfo: deviceInfo,
      expiresAt: expiresAt,
      revokedAt: revokedAt ?? this.revokedAt,
      createdAt: createdAt,
    );
  }
}
