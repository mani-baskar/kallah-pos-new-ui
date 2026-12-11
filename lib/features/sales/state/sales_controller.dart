import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../sales_service.dart';

/// Exposes Work 1's [SalesService] bound to the active encrypted database.
final salesServiceProvider = Provider<SalesService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return SalesService(db, controller: controller);
});

/// Reactive Riverpod controller for Sales & Billing snapshots and mutations.
class SalesController extends AsyncNotifier<SalesSnapshot?> {
  @override
  Future<SalesSnapshot?> build() async {
    final service = ref.watch(salesServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(salesServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final salesControllerProvider =
    AsyncNotifierProvider<SalesController, SalesSnapshot?>(
      SalesController.new,
    );
