import 'package:dotenv/dotenv.dart';

class EnvConfig {
  final String host;
  final int port;
  final String mongoUri;
  final String jwtAccessSecret;
  final String jwtRefreshSecret;
  final Duration jwtAccessTtl;
  final Duration jwtRefreshTtl;
  final int bcryptCost;
  final Duration otpTtl;
  final int otpMaxAttempts;
  final String cleanupCron;
  final Duration unactivatedAccountTtl;
  final int defaultTimeControlSeconds;
  final int defaultIncrementSeconds;
  final Duration clockSyncInterval;
  final Duration reconnectGracePeriod;
  final Duration roomCacheIdleTtl;

  const EnvConfig({
    required this.host,
    required this.port,
    required this.mongoUri,
    required this.jwtAccessSecret,
    required this.jwtRefreshSecret,
    required this.jwtAccessTtl,
    required this.jwtRefreshTtl,
    required this.bcryptCost,
    required this.otpTtl,
    required this.otpMaxAttempts,
    required this.cleanupCron,
    required this.unactivatedAccountTtl,
    required this.defaultTimeControlSeconds,
    required this.defaultIncrementSeconds,
    required this.clockSyncInterval,
    required this.reconnectGracePeriod,
    required this.roomCacheIdleTtl,
  });

  factory EnvConfig.load({String envFilePath = '.env'}) {
    final env = DotEnv(includePlatformEnvironment: true, quiet: true);
    env.load([envFilePath]);

    int readInt(String key, int fallback) {
      final raw = env[key];
      if (raw == null || raw.trim().isEmpty) {
        return fallback;
      }
      return int.tryParse(raw.trim()) ?? fallback;
    }

    String readString(String key, String fallback) {
      final raw = env[key];
      if (raw == null || raw.trim().isEmpty) {
        return fallback;
      }
      return raw.trim();
    }

    return EnvConfig(
      host: readString('HOST', '0.0.0.0'),
      port: readInt('PORT', 8080),
      mongoUri: readString(
        'MONGODB_URI',
        'mongodb://localhost:27017/cotuong_online',
      ),
      jwtAccessSecret: readString(
        'JWT_ACCESS_SECRET',
        'dev_access_secret_replace_in_production_32chars',
      ),
      jwtRefreshSecret: readString(
        'JWT_REFRESH_SECRET',
        'dev_refresh_secret_replace_in_production_32chars',
      ),
      jwtAccessTtl: Duration(
        seconds: readInt('JWT_ACCESS_TTL_SECONDS', 900),
      ),
      jwtRefreshTtl: Duration(
        seconds: readInt('JWT_REFRESH_TTL_SECONDS', 604800),
      ),
      bcryptCost: readInt('BCRYPT_COST', 10),
      otpTtl: Duration(seconds: readInt('OTP_TTL_SECONDS', 300)),
      otpMaxAttempts: readInt('OTP_MAX_ATTEMPTS', 5),
      cleanupCron: readString('CLEANUP_CRON', '*/15 * * * *'),
      unactivatedAccountTtl: Duration(
        hours: readInt('UNACTIVATED_ACCOUNT_TTL_HOURS', 24),
      ),
      defaultTimeControlSeconds: readInt('DEFAULT_TIME_CONTROL_SECONDS', 600),
      defaultIncrementSeconds: readInt('DEFAULT_INCREMENT_SECONDS', 0),
      clockSyncInterval: Duration(
        milliseconds: readInt('CLOCK_SYNC_INTERVAL_MS', 1000),
      ),
      reconnectGracePeriod: Duration(
        seconds: readInt('RECONNECT_GRACE_SECONDS', 60),
      ),
      roomCacheIdleTtl: Duration(
        seconds: readInt('ROOM_CACHE_IDLE_TTL_SECONDS', 1800),
      ),
    );
  }
}
