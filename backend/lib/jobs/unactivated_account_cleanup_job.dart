import 'package:cron/cron.dart';

import '../services/unactivated_account_cleanup_service.dart';

class UnactivatedAccountCleanupJob {
  final UnactivatedAccountCleanupService cleanupService;
  final String cronExpression;
  Cron? _cron;

  UnactivatedAccountCleanupJob({
    required this.cleanupService,
    this.cronExpression = '*/15 * * * *',
  });

  void start() {
    if (_cron != null) {
      return;
    }
    final cron = Cron();
    cron.schedule(Schedule.parse(cronExpression), () async {
      await runOnce();
    });
    _cron = cron;
  }

  Future<UnactivatedAccountCleanupResult> runOnce() {
    return cleanupService.purgeExpiredUnactivatedAccounts();
  }

  Future<void> stop() async {
    final instance = _cron;
    _cron = null;
    if (instance != null) {
      await instance.close();
    }
  }
}
