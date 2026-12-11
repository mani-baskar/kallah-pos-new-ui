import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../purchase_service.dart';

final purchaseServiceProvider = Provider<PurchaseService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return PurchaseService(db, controller: controller);
});

class PurchaseController extends AsyncNotifier<PurchaseSnapshot?> {
  @override
  Future<PurchaseSnapshot?> build() async {
    final service = ref.watch(purchaseServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(purchaseServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final purchaseControllerProvider =
    AsyncNotifierProvider<PurchaseController, PurchaseSnapshot?>(
      PurchaseController.new,
    );
