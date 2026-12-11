import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../dashboard_service.dart';

/// Exposes Work 1's [DashboardService] bound to the active encrypted database.
final dashboardServiceProvider = Provider<DashboardService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return DashboardService(db, controller: controller);
});

/// Reactive Riverpod controller for Dashboard supplemental KPIs & attention items.
class DashboardController extends AsyncNotifier<DashboardSupplementalSnapshot?> {
  @override
  Future<DashboardSupplementalSnapshot?> build() async {
    final service = ref.watch(dashboardServiceProvider);
    if (service == null) return null;
    return service.loadSupplemental();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(dashboardServiceProvider);
      if (service == null) return null;
      return service.loadSupplemental();
    });
  }
}

final dashboardControllerProvider =
    AsyncNotifierProvider<DashboardController, DashboardSupplementalSnapshot?>(
      DashboardController.new,
    );
