import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../assets_service.dart';

final assetsServiceProvider = Provider<AssetsService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return AssetsService(db, controller: controller);
});

class AssetsController extends AsyncNotifier<AssetsSnapshot?> {
  @override
  Future<AssetsSnapshot?> build() async {
    final service = ref.watch(assetsServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(assetsServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final assetsControllerProvider =
    AsyncNotifierProvider<AssetsController, AssetsSnapshot?>(
      AssetsController.new,
    );
