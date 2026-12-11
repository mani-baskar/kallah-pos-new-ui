import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../orders_service.dart';

/// Exposes Work 1's [OrdersService] bound to the active encrypted database.
final ordersServiceProvider = Provider<OrdersService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return OrdersService(db, controller: controller);
});

/// Reactive Riverpod controller for Orders, Tables & Kitchen KOT snapshots.
class OrdersController extends AsyncNotifier<OrdersSnapshot?> {
  @override
  Future<OrdersSnapshot?> build() async {
    final service = ref.watch(ordersServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(ordersServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final ordersControllerProvider =
    AsyncNotifierProvider<OrdersController, OrdersSnapshot?>(
      OrdersController.new,
    );
