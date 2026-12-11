import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../inventory_service.dart';

/// Exposes Work 1's [InventoryService] bound to the active encrypted database.
final inventoryServiceProvider = Provider<InventoryService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return InventoryService(db, controller: controller);
});

/// Reactive Riverpod controller for Inventory & Stock snapshots.
class InventoryController extends AsyncNotifier<InventorySnapshot?> {
  @override
  Future<InventorySnapshot?> build() async {
    final service = ref.watch(inventoryServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh({int? activityFromMs, int? activityToMs}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(inventoryServiceProvider);
      if (service == null) return null;
      return service.load(
        activityFromMs: activityFromMs,
        activityToMs: activityToMs,
      );
    });
  }
}

final inventoryControllerProvider =
    AsyncNotifierProvider<InventoryController, InventorySnapshot?>(
      InventoryController.new,
    );
