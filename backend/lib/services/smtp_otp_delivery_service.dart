import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

import '../models/otp_model.dart';
import 'otp_delivery_service.dart';

class OtpEmailContent {
  final String subject;
  final String body;

  const OtpEmailContent(this.subject, this.body);

  /// Names the game, the code and how long it stays valid (MC-50).
  factory OtpEmailContent.of({
    required String code,
    required OtpPurpose purpose,
    Duration validFor = const Duration(minutes: 5),
  }) {
    final action = switch (purpose) {
      OtpPurpose.activation => 'kích hoạt tài khoản',
      OtpPurpose.resetPassword => 'đặt lại mật khẩu',
    };
    return OtpEmailContent(
      'CoTuongOnline - Mã xác thực',
      'Mã OTP để $action CoTuongOnline của bạn là $code. '
          'Mã có hiệu lực trong ${validFor.inMinutes} phút.',
    );
  }
}

/// Sends codes through an SMTP account taken from the configuration, so no
/// password is stored in the source code (MC-50).
class SmtpOtpDeliveryService implements OtpDeliveryService {
  final String host;
  final int port;
  final String username;
  final String password;
  final String from;
  final bool ssl;
  final Duration validFor;

  const SmtpOtpDeliveryService({
    required this.host,
    required this.port,
    required this.username,
    required this.password,
    required this.from,
    this.ssl = false,
    this.validFor = const Duration(minutes: 5),
  });

  @override
  Future<void> deliverOtp({
    required String email,
    required String code,
    required OtpPurpose purpose,
    required DateTime expiresAt,
  }) async {
    final content = OtpEmailContent.of(
      code: code,
      purpose: purpose,
      validFor: validFor,
    );
    final message = Message()
      ..from = Address(from, 'CoTuongOnline')
      ..recipients.add(email)
      ..subject = content.subject
      ..text = content.body;
    final server = SmtpServer(
      host,
      port: port,
      username: username,
      password: password,
      ssl: ssl,
    );
    await send(message, server);
  }
}
