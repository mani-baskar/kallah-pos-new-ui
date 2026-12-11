import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../suppliers_service.dart';

/// Exposes Work 1's [SuppliersService] bound to the active encrypted database.
final suppliersServiceProvider = Provider<SuppliersService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return SuppliersService(db, controller: controller);
});

/// Reactive Riverpod controller for Suppliers, RFQs & Payables snapshots.
class SuppliersController extends AsyncNotifier<SuppliersSnapshot?> {
  @override
  Future<SuppliersSnapshot?> build() async {
    final service = ref.watch(suppliersServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(suppliersServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final suppliersControllerProvider =
    AsyncNotifierProvider<SuppliersController, SuppliersSnapshot?>(
      SuppliersController.new,
    );
