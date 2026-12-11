import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../cash_service.dart';

final cashServiceProvider = Provider<CashService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return CashService(db, controller: controller);
});

class CashController extends AsyncNotifier<CashSnapshot?> {
  @override
  Future<CashSnapshot?> build() async {
    final service = ref.watch(cashServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(cashServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final cashControllerProvider =
    AsyncNotifierProvider<CashController, CashSnapshot?>(
      CashController.new,
    );
