# KALLAH POS v2 — Flutter (Windows & Android)

Refactored Feature-First Clean Architecture combining **100% of Work 1 (`App_Kallah_POS` · `Prd_v01`) production backend engines** with **Work 2's modern desktop & mobile POS workspace shell**, Riverpod state management, dynamic `LD`/`LT`/`LP` license environment routing, RBAC controls, all 8 Theme Presets, and the OTP-verified Secret Console.

## Key Upgrades

1. **Dynamic License Environment Routing (`lib/core/config/app_environment.dart`)**
   - One universal Windows/Android binary detects the environment automatically from the entered license key:
     - `LD-XXXX-XXXX` → **DEV** (`https://api.kallah.in/dev` · `X-Kallah-Env: dev` · `kallah_pos_dev.db`)
     - `LT-XXXX-XXXX` → **TST** (`https://api.kallah.in/tst` · `X-Kallah-Env: tst` · `kallah_pos_tst.db`)
     - `LP-XXXX-XXXX` → **PRD** (`https://api.kallah.in/prd` · `X-Kallah-Env: prd` · default production DB)
2. **Adaptive Windows & Android Shell (`lib/app/shell/`)**
   - **Windows Desktop (`>= 760px`)**: Collapsible `DesktopSidebarRail`, Multi-Module `WorkspaceTabBar` (keep Sales open in Tab 1 while checking Inventory/Orders in other tabs), `Ctrl+M` Quick Module Launcher, `Ctrl+W` Close Tab, `F2` Jump to Billing, and Windows 11 native title bar tinting.
   - **Android Mobile (`< 760px`)**: Ergonomic `MobileBottomNav` (up to 4 RBAC-filtered shortcuts + Modules menu), compact top bar, and categorized `MobileModuleDrawer`.
3. **8 Preserved Theme Presets (`lib/core/theme/`)**
   - Extracted out of monolithic `app.dart` into `KallahThemePreset` + `KallahThemeTokens` (`ThemeExtension`) + Riverpod `ThemeController`, persisted to SQLite (`ui.theme`).
4. **Role-Based Access Control (`lib/core/security/`)**
   - Enforces `owner`, `manager`, `senior_employee`, and `employee` permissions across Sidebar, Workspace Tabs, Bottom Nav, Launcher, and Administration RBAC Policy Matrix.
5. **Secret Console Preserved (`lib/features/secret_console/` & `lib/Secret Page/`)**
   - 10 taps within 4 seconds on the KALLAH POS brand header triggers `/api/v1/devices/secret-access/request` → 90s lifecycle-locked OTP verification → 4-tab SQLite Inspector & Export Console.

## Clean Architecture Map

```text
lib/
├── main.dart                     # Clean app entry point
├── app.dart                      # Compatibility export for KallahApp
├── app/
│   ├── kallah_app.dart           # Root bootstrap, activation, sync & lifecycle
│   ├── module_registry.dart      # Single source of truth for all 16 POS modules
│   ├── providers/                # Riverpod runtime session providers
│   └── shell/                    # Windows Sidebar, Multi-Tab Bar, Android Bottom Nav, Launcher
├── core/
│   ├── config/                   # Dynamic LD/LT/LP AppEnvironment routing
│   ├── theme/                    # 8 Theme Presets, tokens & Riverpod ThemeController
│   ├── security/                 # RBAC models, controller & PermissionGate
│   ├── widgets/                  # Shared POS design primitives, Theme Picker, RBAC Matrix
│   ├── engines/                  # Unified barrel for all Work 1 shared engines
│   ├── database/                 # Work 1 SQLCipher DB & Data Inject (100% preserved)
│   └── common/                   # Work 1 Controlling, Sync, Print, Scan, Voice, Media, Share
└── features/
    ├── <module>/
    │   ├── *_service.dart        # Work 1 proven DB & sync service
    │   ├── state/                # Riverpod controller wrapping the service
    │   └── *_page.dart           # Module screens & sub-modules
    └── secret_console/           # Facade for Work 1 OTP-verified Secret DB Console
```

## Run on Your PC (Windows & Android)

```bash
# 1. Install Flutter packages (including flutter_riverpod + SQLCipher hooks)
flutter pub get

# 2. Verify static analysis & unit tests
flutter analyze
flutter test test/dynamic_license_and_rbac_test.dart

# 3. Run on Windows Desktop
flutter run -d windows

# 4. Run on Android Device / Emulator
flutter run -d android

# 5. Build Release Artifacts
flutter build windows --release
flutter build apk --release
```
