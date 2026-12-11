import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../branches_service.dart';

final branchesServiceProvider = Provider<BranchesService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return BranchesService(db, controller: controller);
});

class BranchesController extends AsyncNotifier<BranchesSnapshot?> {
  @override
  Future<BranchesSnapshot?> build() async {
    final service = ref.watch(branchesServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(branchesServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final branchesControllerProvider =
    AsyncNotifierProvider<BranchesController, BranchesSnapshot?>(
      BranchesController.new,
    );
