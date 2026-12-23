import 'dart:convert';

import 'package:bcrypt/bcrypt.dart';
import 'package:crypto/crypto.dart';

class PasswordService {
  final int costFactor;

  const PasswordService({this.costFactor = 10});

  String hashPassword(String plainPassword) {
    final salt = BCrypt.gensalt(logRounds: costFactor);
    return BCrypt.hashpw(plainPassword, salt);
  }

  bool verifyPassword(String plainPassword, String passwordHash) {
    if (plainPassword.isEmpty || passwordHash.isEmpty) {
      return false;
    }
    try {
      return BCrypt.checkpw(plainPassword, passwordHash);
    } catch (_) {
      return false;
    }
  }

  String sha256Hex(String value) {
    return sha256.convert(utf8.encode(value)).toString();
  }
}
