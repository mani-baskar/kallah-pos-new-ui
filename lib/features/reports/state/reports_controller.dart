import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../reports_service.dart';

final reportsServiceProvider = Provider<ReportsService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return ReportsService(db, controller: controller);
});

class ReportsController extends AsyncNotifier<ReportsSnapshot?> {
  ReportsPeriod _period = ReportsPeriod.d30;

  ReportsPeriod get activePeriod => _period;

  @override
  Future<ReportsSnapshot?> build() async {
    final service = ref.watch(reportsServiceProvider);
    if (service == null) return null;
    return service.load(period: _period);
  }

  Future<void> selectPeriod(ReportsPeriod period) async {
    _period = period;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(reportsServiceProvider);
      if (service == null) return null;
      return service.load(period: period);
    });
  }
}

final reportsControllerProvider =
    AsyncNotifierProvider<ReportsController, ReportsSnapshot?>(
      ReportsController.new,
    );
