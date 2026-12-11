import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../customers_service.dart';

/// Exposes Work 1's [CustomersService] bound to the active encrypted database.
final customersServiceProvider = Provider<CustomersService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return CustomersService(db, controller: controller);
});

/// Reactive Riverpod controller for Customers, Groups & Loyalty snapshots.
class CustomersController extends AsyncNotifier<CustomersSnapshot?> {
  @override
  Future<CustomersSnapshot?> build() async {
    final service = ref.watch(customersServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(customersServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final customersControllerProvider =
    AsyncNotifierProvider<CustomersController, CustomersSnapshot?>(
      CustomersController.new,
    );
