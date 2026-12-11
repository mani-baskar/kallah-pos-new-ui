import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/app_session_providers.dart';
import '../returns_service.dart';

final returnsServiceProvider = Provider<ReturnsService?>((ref) {
  final db = ref.watch(activeDatabaseProvider);
  if (db == null) return null;
  final controller = ref.watch(controllingEngineProvider);
  return ReturnsService(db, controller: controller);
});

class ReturnsController extends AsyncNotifier<ReturnsSnapshot?> {
  @override
  Future<ReturnsSnapshot?> build() async {
    final service = ref.watch(returnsServiceProvider);
    if (service == null) return null;
    return service.load();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(returnsServiceProvider);
      if (service == null) return null;
      return service.load();
    });
  }
}

final returnsControllerProvider =
    AsyncNotifierProvider<ReturnsController, ReturnsSnapshot?>(
      ReturnsController.new,
    );
