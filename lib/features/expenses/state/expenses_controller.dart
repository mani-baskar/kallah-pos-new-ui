import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../expenses_service.dart';

final expensesServiceProvider = Provider<ExpensesService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return ExpensesService(db, controller: controller);
});

class ExpensesController extends AsyncNotifier<ExpensesSnapshot?> {
  @override
  Future<ExpensesSnapshot?> build() async {
    final service = ref.watch(expensesServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(expensesServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final expensesControllerProvider =
    AsyncNotifierProvider<ExpensesController, ExpensesSnapshot?>(
      ExpensesController.new,
    );
