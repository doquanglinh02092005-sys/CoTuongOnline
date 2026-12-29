enum OtpPurpose {
  resetPassword('reset_password'),
  activation('activation');

  final String value;

  const OtpPurpose(this.value);

  static OtpPurpose fromValue(String value) {
    return switch (value) {
      'reset_password' => OtpPurpose.resetPassword,
      'activation' => OtpPurpose.activation,
      _ => throw ArgumentError.value(value, 'value', 'Invalid OtpPurpose'),
    };
  }
}

class OtpModel {
  final String id;
  final String userId;
  final String email;
  final String codeHash;
  final OtpPurpose purpose;
  final int failedAttempts;
  final int maxAttempts;
  final bool isUsed;
  final bool isLocked;
  final DateTime expiresAt;
  final DateTime createdAt;

  const OtpModel({
    required this.id,
    required this.userId,
    required this.email,
    required this.codeHash,
    required this.purpose,
    required this.expiresAt,
    required this.createdAt,
    this.failedAttempts = 0,
    this.maxAttempts = 5,
    this.isUsed = false,
    this.isLocked = false,
  });

  OtpModel copyWith({
    int? failedAttempts,
    bool? isUsed,
    bool? isLocked,
  }) {
    return OtpModel(
      id: id,
      userId: userId,
      email: email,
      codeHash: codeHash,
      purpose: purpose,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      maxAttempts: maxAttempts,
      isUsed: isUsed ?? this.isUsed,
      isLocked: isLocked ?? this.isLocked,
      expiresAt: expiresAt,
      createdAt: createdAt,
    );
  }
}
