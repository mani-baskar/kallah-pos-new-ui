import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../credit_dues_service.dart';

/// Exposes Work 1's [CreditDuesService] bound to the active encrypted database.
final creditDuesServiceProvider = Provider<CreditDuesService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return CreditDuesService(db, controller: controller);
});

/// Reactive Riverpod controller for Credit & Dues aging and settlements.
class CreditDuesController extends AsyncNotifier<CreditDuesSnapshot?> {
  @override
  Future<CreditDuesSnapshot?> build() async {
    final service = ref.watch(creditDuesServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(creditDuesServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final creditDuesControllerProvider =
    AsyncNotifierProvider<CreditDuesController, CreditDuesSnapshot?>(
      CreditDuesController.new,
    );
