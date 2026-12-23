import '../models/otp_model.dart';

abstract interface class OtpDeliveryService {
  Future<void> deliverOtp({
    required String email,
    required String code,
    required OtpPurpose purpose,
    required DateTime expiresAt,
  });
}

class ConsoleOtpDeliveryService implements OtpDeliveryService {
  const ConsoleOtpDeliveryService();

  @override
  Future<void> deliverOtp({
    required String email,
    required String code,
    required OtpPurpose purpose,
    required DateTime expiresAt,
  }) async {
    print(
      '[OTP:${purpose.value}] recipient=$email code=$code expiresAt=${expiresAt.toUtc().toIso8601String()}',
    );
  }
}
