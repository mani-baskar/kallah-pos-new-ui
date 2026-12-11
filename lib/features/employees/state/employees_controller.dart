import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../employees_service.dart';

final employeesServiceProvider = Provider<EmployeesService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return EmployeesService(db, controller: controller);
});

class EmployeesController extends AsyncNotifier<EmployeesSnapshot?> {
  @override
  Future<EmployeesSnapshot?> build() async {
    final service = ref.watch(employeesServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(employeesServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final employeesControllerProvider =
    AsyncNotifierProvider<EmployeesController, EmployeesSnapshot?>(
      EmployeesController.new,
    );
