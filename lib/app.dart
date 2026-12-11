/// Backwards-compatible root export for `KallahApp`.
///
/// The monolithic 3,200-line `lib/app.dart` from Work 1 has been cleanly
/// decomposed into:
/// - `lib/app/kallah_app.dart` (root bootstrap, activation & lifecycle)
/// - `lib/app/shell/` (adaptive Windows Sidebar + Multi-Tab Bar & Android Bottom Nav)
/// - `lib/core/theme/` (all 8 Theme Presets + semantic tokens)
/// - `lib/core/security/` (RBAC policy engine & guards)
library;

export 'app/kallah_app.dart';
