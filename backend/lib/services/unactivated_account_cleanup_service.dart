import '../repositories/interfaces.dart';

class UnactivatedAccountCleanupResult {
  final int deletedUsers;
  final int deletedProfiles;
  final int deletedOtps;
  final DateTime cutoff;

  const UnactivatedAccountCleanupResult({
    required this.deletedUsers,
    required this.deletedProfiles,
    required this.deletedOtps,
    required this.cutoff,
  });
}

class UnactivatedAccountCleanupService {
  final UserRepository userRepository;
  final ProfileRepository profileRepository;
  final OtpRepository otpRepository;
  final Duration accountTtl;
  final DateTime Function() _clock;

  UnactivatedAccountCleanupService({
    required this.userRepository,
    required this.profileRepository,
    required this.otpRepository,
    this.accountTtl = const Duration(hours: 24),
    DateTime Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc());

  Future<UnactivatedAccountCleanupResult> purgeExpiredUnactivatedAccounts() async {
    final cutoff = _clock().subtract(accountTtl);
    final staleUsers = await userRepository.findDeactivatedBefore(cutoff);
    if (staleUsers.isEmpty) {
      return UnactivatedAccountCleanupResult(
        deletedUsers: 0,
        deletedProfiles: 0,
        deletedOtps: 0,
        cutoff: cutoff,
      );
    }

    final userIds = staleUsers.map((user) => user.id).toList();
    final deletedOtps = await otpRepository.deleteByUserIds(userIds);
    final deletedProfiles = await profileRepository.deleteByUserIds(userIds);
    final deletedUsers = await userRepository.deleteByIds(userIds);

    return UnactivatedAccountCleanupResult(
      deletedUsers: deletedUsers,
      deletedProfiles: deletedProfiles,
      deletedOtps: deletedOtps,
      cutoff: cutoff,
    );
  }
}
