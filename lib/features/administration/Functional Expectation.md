# KALLAH POS — Administration Module Functional Expectation

> **Target repository path:** `lib/features/administration/Functional Expectation.md`  
> **Repository:** `mani-baskar/App_Kallah_POS` · **Branch:** `v1.0.1`  
> **Code snapshot inspected:** `fcaad743b951cda79839e64cc70890cfa271e9e1` (21 Nov 2026)  
> **Document type:** Functional expectation/reference ONLY. Does not approve implementation, alter feature configuration, or design SQL/schema.  
> **Remote status:** Staged Markdown document only; not committed/pushed to GitHub, per instruction.

## A. Module Overview

**Business module:** Administration (existing module ID: `administration`, folder: `lib/features/administration/`). **Purpose:** provide branch-scoped business setup controls, centralized onboarding/data governance, access policy review, device/license visibility, operational defaults, encrypted backup/sync oversight, and diagnostics. The module **must not** create a second copy of Sales, Orders, Inventory, Employee, Credit, or Branches operations.

**Total submodules: 7, fixed order (Overview first).** Admin alone uses UI Kit **Template 04 — Underlined Tabs** (`UiSubModuleStyle.underlinedTabs`). Tab click and content swipe select the same submodule; the Admin tab order is not reorderable. Shared UI Kit includes active-tab horizontal scrolling and idle-hide behavior; any device-specific visual clipping still requires runtime verification.

| Position | Submodule | Current Dart page | Visibility contract (proposed key) | Screen state |
| --- | --- | --- | --- | --- |
| 01 | Overview | `overview_page.dart` | `admin.overview` | Implemented navigation/view |
| 02 | Data Management | `data_management_page.dart; data_import_page.dart; data_import_service.dart` | `admin.data_management` | Implemented navigation/view |
| 03 | Access & Security | `access_security_page.dart` | `admin.access_security` | Implemented placeholder; real functions proposed/future |
| 04 | License & Devices | `license_devices_page.dart` | `admin.license_devices` | Implemented placeholder; real functions proposed/future |
| 05 | Business Settings | `business_settings_page.dart` | `admin.business_settings` | Implemented placeholder; real functions proposed/future |
| 06 | Backup & Sync | `backup_sync_page.dart` | `admin.backup_sync` | Implemented placeholder; real functions proposed/future |
| 07 | System & Maintenance | `system_maintenance_page.dart` | `admin.system_maintenance` | Implemented placeholder; real functions proposed/future |

**Current verified functionality:** Admin entry and seven tab pages; Overview quick links; local v1 XLSX/CSV import including sample templates, local Owner/Manager linked-device check, synced plan quotas, validation, preview, atomic local commit, duplicate matching, success/error feedback. Five remaining submodules are non-operational explanatory UI placeholders. They are not evidence that policy editing, backup, sync retry, printer setup, device changes or software updates are implemented.

**Read-only verification of related modules:** Dashboard page exists; Sales, Inventory, and Orders have implemented Dart pages/services; other registered business feature folders were largely placeholders at this snapshot. Credit & Dues was discussed separately but not present as one of these 15 direct folder names. The currently checked tree contained **no** file named `Functional Expectation.md`.

### Feature ownership, names and authorization

1. **Module visibility:** current local SQLite registry is named `app_modules` in code (user-facing “modules”). Its existing `module_key` for this module is **`administration`**, with effective enabled `0 = Hide`, `1 = Show`. The global menu and protected entry both respect the active device/module selection. Never read another branch’s operational data.
2. **Submodule visibility:** desired local features registry is `app_features` (user-facing “features”); propose `admin.overview`, `admin.data_management`, etc. `0` hides that tab and all links to it; `1` means only potentially available, still subject to actor/plan permission. **These actual keys are not yet verified in the synced catalog.**
3. **Function visibility:** proposed keys below follow `admin.<submodule>.<snake_case_function>`. `0` hides/disables every button, option, chart, menu entry and shortcut for the function. On direct invocation, validate the same effective local feature + user/device role/plan checks; deny safely with role-restricted or plan-upgrade explanation when appropriate.
4. **Important distinction:** `Implemented` in a row means **the described UI/service operation exists in inspected Dart code**, **not** that the proposed canonical `admin.*` feature key is already seeded, toggled or enforced. All new canonical function keys here are a **proposed contract**, pending catalog/authorization verification (NV-01/NV-02).
5. **No duplicated keys:** one business function has one primary owner. Administration owns generic batch orchestration, settings/access presentation and system oversight. Inventory owns actual product/stock edits, Sales owns invoice creation and sales-history import, Orders owns tables/orders, Employees owns people/salary, Branches owns branch profiles, Credit owns collections and due settlement when approved. Consumer UI calls the owner’s service/key; it does not mint an alias key.
6. **Offline-first and active branch:** use only the device’s activated, authorized local branch identity for all operational reads and writes; hosting distributes authoritative license/roster/feature config and receives/returns synchronization and approved backups. Activation/authentication are existing security-control-plane exceptions, not a license to run business processing online. Never show other branches’ balances, staff, profits, transactions or backup contents in POS.
7. **Roles and safeguards:** do not equate visibility with permission. Preserve Owner/Manager import restrictions currently enforced locally; higher-risk license/access/security actions require explicit authoritative approval and audit. No biometric raw data, PIN, license secret, OTP or SQLCipher key appears in export, audit display or workbook.

### Status definitions

- **Implemented:** verified current screen/service or engine behavior in the inspected source; external device/runtime acceptance not inferred.
- **Proposed:** approved/identified functional expectation or next functional design; no verified production operation in this submodule.
- **Future:** requires a distinct product/permission/data contract or other module integration before implementation. “Needs Verification” items are explicitly tracked in §E.

## B. Submodule Functional Tables

### 1. Overview

**Purpose:** Administration landing page: six section shortcuts, Admin-only Template 04 navigation, and future operational-control summaries.  
**UI file:** `overview_page.dart`  
**Submodule visibility key:** `admin.overview` (proposed; requires effective local `app_features` validation).  
**Display items:** Seven Template 04 tabs (Overview first); six shortcut cards; introductory message; future health/sync/license/role-filtered cards.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Overview workspace & Template 04 navigation | Intention: Provide the Administration landing workspace and tab navigation shell. Covers opening Overview fixed in position 1, switching the seven Admin-only Template 04 Underlined Tabs by click or swipe, auto-scrolling the active tab into view with idle auto-hide, and navigating to the six Admin submodules via quick-access cards without fabricated KPIs. | `admin.overview.open` | Administration / Overview | Administration | Admin quick-access UI; shared Flutter navigation, no SQLite read. | Implemented |
| System status summary | Intention: Read-only local cards for activation, data freshness and app version, with no cross-branch totals Covers: Current device/branch local SystemSync and activation cache -> overview display. | `admin.overview.system_status_summary` | Administration / Overview | Administration; Dashboard | Current device/branch local SystemSync and activation cache -> overview display. | Proposed |
| Sync attention card | Intention: Show local pending/failed sync counts and open Backup & Sync. Covers: no duplicate queue processor (SyncEngine local queue diagnostics -> overview alert -> Admin Backup & Sync page). | `admin.overview.sync_attention` | Administration / Overview | Administration; Dashboard | SyncEngine local queue diagnostics -> overview alert -> Admin Backup & Sync page. | Proposed |
| License alert card | Intention: Show active device plan validity/expiry warning and open License & Devices Covers: Local SystemSync license/plan snapshots -> alert; owner-sensitive values permission filtered. | `admin.overview.license_attention` | Administration / Overview | Administration; Dashboard | Local SystemSync license/plan snapshots -> alert; owner-sensitive values permission filtered. | Proposed |
| Role-aware shortcuts | Intention: Hide unavailable shortcut cards rather than rendering disabled business functions Covers: Effective local module/feature + current actor permissions -> filtered cards and denied direct invokes. | `admin.overview.permission_filtered_shortcuts` | Administration / Overview | Administration | Effective local module/feature + current actor permissions -> filtered cards and denied direct invokes. | Proposed |

### 2. Data Management

**Purpose:** Centralized, auditable onboarding/import/export administration, not ownership of Inventory/Sales/People transactions.  
**UI file:** `data_management_page.dart; data_import_page.dart; data_import_service.dart`  
**Submodule visibility key:** `admin.data_management` (proposed; requires effective local `app_features` validation).  
**Display items:** Excel/CSV toggle; dataset dropdown; XLSX/CSV template download; picker; validation/error preview; confirm local save; error/success message; future export/history tools.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Data Management workspace & dataset selector | Intention: Open the centralized onboarding import workspace and select the target format/dataset. Covers launching DataImportPage, toggling between multi-sheet XLSX and single-dataset CSV modes, and selecting supported v1 datasets (Units, Categories, Products, Stock & Prices, Customers, Suppliers, Employees, or Staff). | `admin.data_management.open` | Administration / Data Management | Administration; Inventory; Customers; Suppliers; Employees | DataManagementPage -> DataImportPage -> DataImportService -> local activated SQLCipher database. | Implemented |
| Download XLSX & CSV onboarding templates | Intention: Provide standardized offline sample files for data onboarding. Covers generating and saving the v1 eight-sheet XLSX onboarding template and dataset-specific CSV header/example templates locally without implying v2 nine-sheet compatibility. | `admin.data_management.download_excel_template` | Administration / Data Management | Administration; Inventory; Customers; Suppliers; Employees | DataImportService.excelSample -> device save dialog; v1 sheet set only. | Implemented |
| File selection, schema validation & error preview | Intention: Inspect and validate uploaded onboarding files before any database write. Covers picking local XLSX/CSV files (enforcing the 12 MB size cap and 10,000-row limit), validating sheet/header/type structure, and previewing row/error counts (up to 30 detailed errors) while blocking save on invalid drafts. | `admin.data_management.validate_import` | Administration / Data Management | Administration; Inventory; Customers; Suppliers; Employees | In-memory draft and source data -> local validation result; no persistent mutation. | Implemented |
| Atomic local import commit, rollback & summary | Intention: Persist validated import batches safely into the active branch database. Covers executing DataImportService.commit inside a single SQLCipher transaction with all-or-nothing rollback on any row failure, capturing outbound business sync events, and displaying inserted/updated record counts. | `admin.data_management.confirm_local_import` | Administration / Data Management | Administration; Inventory; Customers; Suppliers; Employees | DataImportService.commit -> single AppDatabase transaction -> business records -> local sync capture. | Implemented |
| Import role authorization & plan quota check | Intention: Gate master data imports by device/role authority and subscription plan limits. Covers verifying activated branch binding, active mapped device, locally cached Owner/Manager role permission (failing closed offline if missing), and enforcing synced plan.import_limits quotas before write. | `admin.data_management.verify_import_access` | Administration / Data Management | Administration; Sales History Import; Inventory; Employees | DataImportService.accessError/_requireAccess -> verified local device/user/role; fail closed without cache. | Implemented |
| Duplicate identity matching | Intention: Match supported import records by established code or phone. Covers: update allowed existing record, not blind duplicates (Current importer identity rules -> local existing lookup -> insert/update; complex collisions need review). | `admin.data_management.duplicate_record_check` | Administration / Data Management | Administration; Inventory; Customers; Suppliers; Employees | Current importer identity rules -> local existing lookup -> insert/update; complex collisions need review. | Implemented |
| Authorized branch data export & job history | Intention: Provide controlled data extraction and import/export job traceability for the active branch. Covers generating sensitive-field-redacted CSV/XLSX dataset exports and logging actor, dataset, timestamp, summary, and validation reports in local job history. | `admin.data_management.export_business_data` | Administration / Data Management | Administration; Reports & Analytics; Customers; Suppliers; Employees | Read local SQLite active-branch records -> redacted export file; no new backup processing. | Proposed |
| Duplicate/data-quality review | Intention: Provide preview-first safe duplicate detection and controlled remediation, not bulk destructive merges Covers: Existing masters -> candidate review -> owner-authorized business module edit API; no direct writes yet. | `admin.data_management.data_quality_review` | Administration / Data Management | Administration; Inventory; Customers; Suppliers; Employees | Existing masters -> candidate review -> owner-authorized business module edit API; no direct writes yet. | Future |
| v2 onboarding mapping | Intention: Support nine-sheet v2 onboarding draft only after field/ownership/permission mapping is approved Covers: KALLAH_Customer_Onboarding_v2 / Import_Schema_Mapping_v2 draft -> planned branch-scoped import adapters. | `admin.data_management.v2_onboarding_mapping` | Administration / Data Management | Administration; Branches; Employees; Inventory; Customers; Suppliers; Assets & Maintenance; Credit & Dues | KALLAH_Customer_Onboarding_v2 / Import_Schema_Mapping_v2 draft -> planned branch-scoped import adapters. | Future |

### 3. Access & Security

**Purpose:** Admin policy visibility, audit and access review; Employee profiles and Dashboard privacy values stay with primary owners.  
**UI file:** `access_security_page.dart`  
**Submodule visibility key:** `admin.access_security` (proposed; requires effective local `app_features` validation).  
**Display items:** Existing three placeholder cards for roles/permissions, login/session security, audit; future policy matrix and secured viewer.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Access & Security placeholder | Intention: Display planned roles, session/security, and activity-log sections without active mutations Covers: Static page with three planned cards; no policy DB writes. | `admin.access_security.open` | Administration / Access & Security | Administration | Static page with three planned cards; no policy DB writes. | Implemented |
| Role permission matrix & actor-role mapping review | Intention: Inspect branch access roles and user-device role bindings. Covers displaying the four POS roles (Employee, Senior Employee, Manager, Owner), effective branch permissions, and synced device-to-user role assignments without mutating Employee HR profiles. | `admin.access_security.role_permission_matrix` | Administration / Access & Security | Administration; Employees; all business modules; License & Devices | Read local authenticated user/branch roster + synchronized access policy -> role matrix. | Proposed |
| Per-function access policy | Intention: Assign/review View/Add/Edit/Delete or action-specific access for canonical keys, subject to authoritative plan constraints Covers: Authorized policy change workflow -> validated local/cache state -> governed central distribution; never bypass plan. | `admin.access_security.function_permission_policy` | Administration / Access & Security | Administration; all business modules | Authorized policy change workflow -> validated local/cache state -> governed central distribution; never bypass plan. | Proposed |
| Permission-denied feedback | Intention: When a hidden action is invoked directly, reject access and show a role restriction/plan-upgrade explanation as applicable Covers: Local feature/actor policy check on entry and service operation -> denial message, no data write. | `admin.access_security.access_denied_feedback` | Administration / Access & Security | Administration; all business modules | Local feature/actor policy check on entry and service operation -> denial message, no data write. | Proposed |
| Session inactivity lock & step-up authentication policy | Intention: Protect unattended devices and high-risk administrative actions. Covers configuring inactivity session lock rules and requiring OS biometric/PIN reconfirmation for sensitive Admin operations without storing raw biometric secrets. | `admin.access_security.session_timeout_policy` | Administration / Access & Security | Administration; License & Devices | Approved security policy -> local session guard; authentication implementation to be agreed. | Proposed |
| Administrative activity log & masked change detail | Intention: Audit local administrative changes within the active branch. Covers filtering administrative events by actor, action, and timestamp and inspecting permission-filtered before/after value diffs with secrets masked. | `admin.access_security.audit_log_view` | Administration / Access & Security | Administration; Reports & Analytics | Local application audit events -> authorized Admin list, no cross-branch reads. | Proposed |
| Critical policy approval & OTP recovery handoff | Intention: Govern high-risk security mutations and administrative recovery. Covers requiring explicit Owner approval for critical policy changes and delegating device/admin recovery to the existing ActivationService OTP workflow. | `admin.access_security.critical_change_approval` | Administration / Access & Security | Administration; License & Devices; Secret Page / Activation | Request -> approval decision -> authenticated local/central policy update, audited and fail-closed. | Future |

### 4. License & Devices

**Purpose:** Read active plan/license/device status and route centrally authorized device operations.  
**UI file:** `license_devices_page.dart`  
**Submodule visibility key:** `admin.license_devices` (proposed; requires effective local `app_features` validation).  
**Display items:** Existing three placeholder cards for subscription/plan, devices, activation; future local snapshot counters and authorized requests.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| License & Devices placeholder | Intention: Display planned subscription, assigned-device, activation cards. Covers: no device mutation (Static page and explanatory disclaimer). | `admin.license_devices.open` | Administration / License & Devices | Administration | Static page and explanatory disclaimer. | Implemented |
| Subscription plan, license validity & renewal status | Intention: Provide complete visibility into the active branch subscription and license lifecycle. Covers displaying the current plan tier (Mini, Silver, Gold, Diamond), active/expired/revoked license status, expiry countdown, and SystemNotice renewal/extension alerts without exposing license keys. | `admin.license_devices.plan_summary` | Administration / License & Devices | Administration; Dashboard; Activation | Local SystemSync/app settings snapshot -> read-only current branch plan. | Proposed |
| Device slot use | Intention: Compare currently assigned active devices to allowed plan slots for active branch Covers: Local plan limits + branch device roster -> used/allowed display; no other-branch details. | `admin.license_devices.device_quota` | Administration / License & Devices | Administration | Local plan limits + branch device roster -> used/allowed display; no other-branch details. | Proposed |
| Authorized device list | Intention: List locally cached device status and identifiers scoped to the active branch Covers: AppDataProvider branch.devices / SystemSync roster -> local read-only list. | `admin.license_devices.device_list` | Administration / License & Devices | Administration | AppDataProvider branch.devices / SystemSync roster -> local read-only list. | Proposed |
| Device-to-user assignment | Intention: Review linked user and role for a device. Covers: show unknown assignment as unverified (Locally synced branch device/user map -> authorized read-only display). | `admin.license_devices.device_user_mapping` | Administration / License & Devices | Administration; Employees; Access & Security | Locally synced branch device/user map -> authorized read-only display. | Proposed |
| Activation health | Intention: Show local activation validity and any required reactivation / connectivity state Covers: Existing ActivationSession verification cache -> local diagnostic; never copy license key. | `admin.license_devices.activation_health` | Administration / License & Devices | Administration; Activation | Existing ActivationSession verification cache -> local diagnostic; never copy license key. | Proposed |
| Authorized device reassignment & license rotation request | Intention: Route high-trust device and license lifecycle requests through central authorization. Covers Owner-approved device reassignment/revocation requests and authenticated license rotation without local key generation. | `admin.license_devices.device_reassignment_request` | Administration / License & Devices | Administration; Employees; Branches; Activation | Owner-approved request -> centrally validated command -> SystemSync roster refresh. | Future |

### 5. Business Settings

**Purpose:** Branch-authorized operating defaults shared by billing and printing, without duplicating business CRUD.  
**UI file:** `business_settings_page.dart`  
**Submodule visibility key:** `admin.business_settings` (proposed; requires effective local `app_features` validation).  
**Display items:** Existing three placeholder cards for tax/invoice, receipt/printer, business period; future safe configuration controls.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Business Settings workspace & branch identity preview | Intention: Present branch operating defaults and read-only shop/receipt identity. Covers opening Business Settings cards and previewing active-branch display metadata while delegating branch profile edits to Branches. | `admin.business_settings.open` | Administration / Business Settings | Administration; Branches | Static cards only; no settings currently saved here. | Implemented |
| GST, tax & currency display defaults | Intention: Define branch-level default tax treatment and currency formatting. Covers setting default GST/tax calculation rules for Sales and Purchase (without replacing per-product Inventory tax attributes) and local currency display formatting. | `admin.business_settings.tax_defaults` | Administration / Business Settings | Administration; Sales & Billing; Purchase; Expenses; Cash Handling | Approved local configuration -> existing Sales/Purchase tax calculators; per-item tax uses Inventory. | Proposed |
| Financial year and periods | Intention: Configure financial year boundaries and fiscal display preferences Covers: Authorized branch settings -> consistent period labels and date filters. | `admin.business_settings.financial_period` | Administration / Business Settings | Administration; Reports & Analytics; Sales & Billing | Authorized branch settings -> consistent period labels and date filters. | Proposed |
| Invoice numbering rule | Intention: Define safe branch-specific bill numbering format and validation, preserving Sales as invoice owner Covers: Approved settings -> Sales invoice creation service -> branch-unique invoice numbers. | `admin.business_settings.invoice_numbering` | Administration / Business Settings | Administration; Sales & Billing; Returns & Refunds | Approved settings -> Sales invoice creation service -> branch-unique invoice numbers. | Proposed |
| Receipt template | Intention: Select receipt formatting, logo/footer and layout, separate from Sales transaction calculations Covers: Local receipt preferences + brand assets -> Sales print/share presentation. | `admin.business_settings.receipt_template` | Administration / Business Settings | Administration; Sales & Billing | Local receipt preferences + brand assets -> Sales print/share presentation. | Proposed |
| Bill-printer configuration | Intention: Select printer destination/paper size and test setup, keeping payment posting in Sales Covers: Local OS printer capabilities/preferences -> print adapter; no invoice mutation. | `admin.business_settings.printer_setup` | Administration / Business Settings | Administration; Sales & Billing; Orders & Tables | Local OS printer capabilities/preferences -> print adapter; no invoice mutation. | Proposed |
| Barcode-label printer | Intention: Configure compatible label/barcode printer profile. Covers: product barcode ownership remains Inventory (Local device/printer settings -> Inventory label rendering/printing). | `admin.business_settings.barcode_printer_setup` | Administration / Business Settings | Administration; Inventory & Stock | Local device/printer settings -> Inventory label rendering/printing. | Proposed |
| Locale formatting, config validation & safe defaults restore | Intention: Ensure consistent cross-platform formatting and safe configuration updates. Covers configuring Android/Windows IST date-number locale formatting, validating settings drafts before commit, and restoring previous safe defaults. | `admin.business_settings.settings_validation` | Administration / Business Settings | Administration; all UI modules; Sales & Billing; Reports & Analytics | Local settings draft -> validation -> authorized commit/audit and restore path. | Future |

### 6. Backup & Sync

**Purpose:** Manage local encrypted backup/recovery and observe shared business/SystemSync engines without duplicating them.  
**UI file:** `backup_sync_page.dart`  
**Submodule visibility key:** `admin.backup_sync` (proposed; requires effective local `app_features` validation).  
**Display items:** Existing three placeholder cards for encrypted backup, restore, sync; future status/history/retry.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Backup & Sync placeholder | Intention: Display planned encrypted backup, safe restore and sync status cards. Covers: no process executed (Static cards with explicit planned-state messages). | `admin.backup_sync.open` | Administration / Backup & Sync | Administration | Static cards with explicit planned-state messages. | Implemented |
| Encrypted local backup, history & DB integrity check | Intention: Safeguard local SQLCipher data through encrypted snapshots and health verification. Covers creating active-branch encrypted backups without exposing keys, running non-destructive SQLite integrity checks, and listing backup history/verification status. | `admin.backup_sync.create_encrypted_backup` | Administration / Backup & Sync | Administration; System & Maintenance | Existing SQLCipher data -> protected file export via approved backup service; no plaintext intermediate. | Proposed |
| Backup eligibility preview, snapshot restore & retention | Intention: Govern safe recovery and lifecycle management of encrypted local backups. Covers pre-restore tenant/branch/device binding and version validation, audited snapshot restoration with sync reconciliation, and backup retention cleanup policies. | `admin.backup_sync.restore_preview` | Administration / Backup & Sync | Administration | Encrypted candidate -> local metadata/integrity validation -> explicit confirmation screen. | Proposed |
| Business sync queue & timestamp diagnostics | Intention: Monitor local-to-hosting business synchronization progress for the active branch. Covers displaying pending, synced, and failed SyncEngine queue counts along with last attempt/success timestamps and offline/error reasons. | `admin.backup_sync.business_sync_queue` | Administration / Backup & Sync | Administration; Dashboard | Existing SyncEngine queue/snapshot -> read-only counts and diagnostics. | Proposed |
| Retry business sync | Intention: Trigger existing SyncEngine.syncOnce safely with status feedback. Covers: do not send unauthorized records (User action -> existing SyncEngine -> local queue and sync status update). | `admin.backup_sync.retry_business_sync` | Administration / Backup & Sync | Administration; Dashboard | User action -> existing SyncEngine -> local queue and sync status update. | Proposed |
| SystemSync status | Intention: Show last system-catalog/roster/license sync and failures separately from business queue Covers: Existing hourly SystemSync local metadata -> read-only status. | `admin.backup_sync.system_sync_status` | Administration / Backup & Sync | Administration; License & Devices; System & Maintenance | Existing hourly SystemSync local metadata -> read-only status. | Proposed |
| Conflict review | Intention: Review sync conflict metadata and route to owning business module for resolution Covers: SyncEngine conflict -> branch-scoped review -> owning module action (not generic admin edit). | `admin.backup_sync.sync_conflict_review` | Administration / Backup & Sync | Administration; Sales & Billing; Inventory; Orders & Tables | SyncEngine conflict -> branch-scoped review -> owning module action (not generic admin edit). | Future |

### 7. System & Maintenance

**Purpose:** Read system readiness, catalog, updates and diagnostics; change central config only through approved pathways.  
**UI file:** `system_maintenance_page.dart`  
**Submodule visibility key:** `admin.system_maintenance` (proposed; requires effective local `app_features` validation).  
**Display items:** Existing three placeholder cards for modules/features, app updates, diagnostics; future safe, read-only system checks.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| System & Maintenance placeholder | Intention: Show Modules & Features, App updates, Diagnostics cards. Covers: no toggles or installs (Static page; not a real diagnostics command center yet). | `admin.system_maintenance.open` | Administration / System & Maintenance | Administration | Static page; not a real diagnostics command center yet. | Implemented |
| Module status viewer | Intention: List active-branch local module on/off status, source and effective value Covers: Existing local app_modules / provider -> read-only visibility listing. | `admin.system_maintenance.module_catalog_status` | Administration / System & Maintenance | Administration; all modules | Existing local app_modules / provider -> read-only visibility listing. | Proposed |
| Feature status viewer | Intention: List local effective feature availability and pending catalog freshness Covers: Existing SystemSync app_features snapshot -> read-only canonical-key list; do not invent keys. | `admin.system_maintenance.feature_catalog_status` | Administration / System & Maintenance | Administration; all modules | Existing SystemSync app_features snapshot -> read-only canonical-key list; do not invent keys. | Proposed |
| Catalog change request, notice history & temp cache cleanup | Intention: Support governed system maintenance and catalog requests without risking business data. Covers requesting central module/feature changes within plan ceilings, reviewing SystemSync notice history, and clearing approved temporary caches without touching SQLite or keys. | `admin.system_maintenance.safe_cache_cleanup` | Administration / System & Maintenance | Administration; all modules; Dashboard | Scoped temp cache -> preview and confirmation -> auditable cleanup. | Future |
| App version, update availability & installer handoff | Intention: Track installed application version and manage approved platform updates. Covers displaying active build/version metadata, reading SystemNotice update availability/compatibility, and handing off to user-confirmed signed Android/Windows update installers. | `admin.system_maintenance.update_availability` | Administration / System & Maintenance | Administration | Existing SystemNotice app_update metadata -> read-only check. | Proposed |
| System health, storage metrics & sanitized error logs | Intention: Provide read-only operational diagnostics for the local device and database. Covers checking SQLCipher DB accessibility, auth/sync service health, on-device storage usage warnings, and privacy-redacted local error logs. | `admin.system_maintenance.app_health` | Administration / System & Maintenance | Administration; Backup & Sync | Local service health readers -> Admin diagnostics; no external availability assumptions. | Proposed |

## C. Cross-Module Dependency Matrix

**Rule:** entries below count **one dependency each**. They describe interactions, not additional functions and not runtime-verified canonical keys outside the Administration module. Other modules consume the **same** owner function; no duplicate consumer key.

| Function Key | Owner | Consumers | Expected interaction |
| --- | --- | --- | --- |
| `admin.overview.open` | Administration / Overview | All six Administration submodules | Navigation only; target tab/function is separately permission-gated. |
| `admin.overview.system_status_summary` | Administration / Overview | Dashboard | Consume local application health/activation state; do not expose other branches. |
| `admin.overview.sync_attention` | Administration / Overview | Dashboard; Backup & Sync | Reuse local queue diagnostics; click opens Backup & Sync, not separate sync logic. |
| `admin.overview.license_attention` | Administration / Overview | Dashboard; License & Devices | Reuse SystemSync license snapshot, no local license mutation. |
| `admin.data_management.download_excel_template` | Administration / Data Management | Inventory; Customers; Suppliers; Employees | One canonical generic v1 onboarding template, not duplicated across modules. |
| `admin.data_management.open` | Administration / Data Management | Inventory; Customers; Suppliers; Employees | Generic dataset selector delegates domain validation to appropriate shared service. |
| `admin.data_management.validate_import` | Administration / Data Management | Inventory; Customers; Suppliers; Employees | Generic parser/validation reused with module-specific rules. |
| `admin.data_management.confirm_local_import` | Administration / Data Management | Inventory; Customers; Suppliers; Employees | Admin owns batch orchestration; destination domain owns record semantics. |
| `admin.data_management.verify_import_access` | Administration / Data Management | Sales History Import; Inventory; Employees | Sales module currently reuses this local Owner/Manager policy method. Single synchronized plan limit check used for authorized imports/master writes. |
| `admin.data_management.duplicate_record_check` | Administration / Data Management | Customers; Suppliers; Employees; Inventory | Centralized duplicate validation for import; records remain domain-owned. |
| `admin.data_management.export_business_data` | Administration / Data Management | Reports; Customers; Suppliers; Employees | Admin owns generic export control; domain-specific report layouts stay with Reports. |
| `admin.data_management.v2_onboarding_mapping` | Administration / Data Management | Branches; Employees; Inventory; Customers; Suppliers; Assets; Credit | Future nine-sheet importer routes rows to canonical owning domains. |
| `admin.access_security.role_permission_matrix` | Administration / Access & Security | All business modules; Employees; License & Devices | One effective actor/role permission policy; modules consume, do not duplicate. Review branch identity/roles; employee profile CRUD owned by Employees. |
| `admin.access_security.function_permission_policy` | Administration / Access & Security | All business modules | Apply canonical effective feature visibility + actor authorization on UI and service calls. |
| `admin.access_security.access_denied_feedback` | Administration / Access & Security | All business modules | Centralized denied/upgrade/access message for direct and navigated entry. |
| `admin.access_security.audit_log_view` | Administration / Access & Security | Reports & Analytics | Audit viewer is Admin-owned; Reports may show read-only operational metrics. |
| `admin.license_devices.plan_summary` | Administration / License & Devices | Dashboard; System & Maintenance | Local plan snapshot reused; no cross-branch plan details. Consume existing SystemNotice extension/renewal events. |
| `admin.license_devices.device_list` | Administration / License & Devices | Access & Security; Employees | Read local authorized device roster, no alternate user registry. |
| `admin.business_settings.tax_defaults` | Administration / Business Settings | Sales; Purchase | Settings owner only; transaction tax calculations remain Sales/Purchase-owned. |
| `admin.business_settings.invoice_numbering` | Administration / Business Settings | Sales; Returns | Settings owner only; invoice generation remains Sales-owned. |
| `admin.business_settings.receipt_template` | Administration / Business Settings | Sales | Shared layout config used by Sales receipt output. |
| `admin.business_settings.printer_setup` | Administration / Business Settings | Sales; Orders | Device print profile used by document printers; not a second billing workflow. |
| `admin.business_settings.barcode_printer_setup` | Administration / Business Settings | Inventory | Printer profile only; product barcode registry owned by Inventory. |
| `admin.backup_sync.business_sync_queue` | Administration / Backup & Sync | Dashboard; Sales; Inventory; Orders | Read common SyncEngine state; business queues remain single implementation. |
| `admin.backup_sync.retry_business_sync` | Administration / Backup & Sync | Dashboard; all business modules | Trigger existing SyncEngine once, never create module-specific sync stacks. |
| `admin.backup_sync.system_sync_status` | Administration / Backup & Sync | License & Devices; System & Maintenance | Read hourly catalog/roster/license sync distinct from business sync. |
| `admin.backup_sync.sync_conflict_review` | Administration / Backup & Sync | Sales; Inventory; Orders; Purchase | Conflict details link back to owning domain for business resolution. |
| `admin.system_maintenance.module_catalog_status` | Administration / System & Maintenance | All business modules | Read authoritative local module availability; menu remains global shell-owned. |
| `admin.system_maintenance.feature_catalog_status` | Administration / System & Maintenance | All business modules | Read effective feature-key catalog; per-function UI consumes it. |
| `admin.system_maintenance.update_availability` | Administration / System & Maintenance | Dashboard | Consume existing app_update notice/version, not duplicate updater. |
| `admin.system_maintenance.app_health` | Administration / System & Maintenance | Backup & Sync | Read local diagnostics, no hosting business operations. |

### Owner boundaries and future integration

- **Inventory & Stock:** owns product/category/unit records, price, stock movements, barcode registry, stock ledger, and stock adjustments. Admin Data Management owns generic onboarding and shared import validation; Inventory UI already reuses `DataImportService`. **Future Integration:** broader import mapping and branch-safe barcode catalog.
- **Sales & Billing:** owns invoice creation, sale payment collection and historical invoice import. Current Sales `Bulk Import` already reuses Admin import parsing/access methods but invokes `SalesService.importHistory`; **do not rename this Sales-owned business operation to `admin.data_management.*`**. **Future Integration:** receipt/printer defaults and config-aware invoice formatting.
- **Orders & Tables:** owns new/live orders, table assignment, kitchen tickets and order history; an open order must not become an Admin billing operation. **Future Integration:** shared device printer profile for KOT receipts.
- **Customers / Suppliers:** own contact and party lifecycle; Admin may bulk-import their masters with approved privacy/duplicate policy, but does not own dues or collections.
- **Employees:** owns staff profiles, compensation/payroll, attendance and staff counts; Admin owns access policy and device/role permission review, not salary or staff CRUD.
- **Branches:** maintains branch profile and permissible setup; activated POS reads only its **one** branch. Admin never provides all-branch comparison or global profit/staff views.
- **Cash Handling / Expenses / Returns & Refunds / Purchase / Assets & Maintenance:** each remains the owner of its financial or physical business transaction; Admin only supplies configuration, controlled import, system health, export and backup. **Future Integration:** their approved module services become consumers of centralized policies.
- **Reports & Analytics:** owns analytical aggregations, history and exported reports; Admin owns generic authorized backup/data extract and security audit viewer, without recreating reporting charts in Admin.
- **Dashboard:** owns its branch-level KPI cards and financial privacy presentation; Admin Overview may show only system-control summaries (license/sync/health). No Sales KPI duplicate.
- **Credit & Dues:** discussed as separate domain for receivables/payables, collections/settlements; Sales owns credit-bill initiation, Credit owns follow-up/collection workflow. It is **not** currently an Administration submodule; its direct feature folder and canonical key still need approval/verification.
- **Core shared providers:** `UiSubModuleNavigation` owns tab UI; `AppDataProvider`/`AppDatabase` own local reads and lifecycle; `SystemSync` distributes central license, plan, roster, module/feature config; `SyncEngine` owns business push/pull. Admin consumes existing services; it never duplicates core engines.

## D. Architecture and Visibility Acceptance Criteria

1. Given the module effective enabled=0, Administration is absent from drawer/quick menus; a direct call is denied even with a remembered route.
2. Given any submodule effective enabled=0, its tab, Overview shortcut, inbound deep link and all function entry points are hidden/rejected; no placeholder leaks a restricted feature.
3. Given a function effective enabled=0, hide all UI entry points (button/menu/chart/action); service-side invocations reject regardless of UI state.
4. Given function enabled=1 but current user/device lacks role or plan allowance, deny and show clear access restriction/upgrade guidance; no implicit elevation.
5. Given locally cached feature/plan/device roster is missing or stale where mandatory, fail closed for sensitive writes and do not bypass to hosting at action time.
6. Given a device authorized for Branch A, no Admin screen, export, backup, logs or diagnostics can show Branch B transactional or employee data.
7. Given offline device, current approved local Excel/CSV import works with cached credentials/quotas; its changes commit locally then normal business sync runs separately.
8. Given an invalid/import over-limit XLSX/CSV, show errors without partial saved rows; an explicit confirmation and final permission check are mandatory.
9. Given long Template 04 tab labels, active tab must remain discoverable via horizontal scroll without truncated selected label; verify on Windows and mobile.
10. Given a sensitive action, verify actor/role/feature/branch at both UI and service boundary; do not put raw credentials, secrets or keys in a workbook/export.
11. Given system-catalog updates, use the same local effective module/feature visibility for Admin as all other modules after authorized SystemSync.
12. Given a proposed backup/restore or license/device change, no action is allowed until a separate reviewed design/approval provides secure, auditable implementation.

**No database design:** this document intentionally contains no `CREATE/ALTER`, migration plan, hosting schema or guessed table fields. System and local registry references are existing code names only, not new schema assumptions.

## E. Open Decisions / Conflicts / Needs Verification

| Reference | Topic | Needs Verification / Decision |
| --- | --- | --- |
| NV-01 | Namespace mapping | Actual module id is `administration`; proposed human-readable canonical namespace is `admin`. No proof that hosted `feature_key` catalogue currently has `admin.*`. Determine final namespace/alias before feature publishing. |
| NV-02 | Function/submodule gates | `app_features` cache and `readSystemFeatures()` exist; no verified Administration-page per-submodule or per-function enforcement today. Confirm exact effective global/branch override and role/plan precedence. |
| NV-03 | Policy administration ownership | What actions Owner can grant to Manager/Senior Employee/Employee, and which license/role operations require remote approval, are not fully specified in directly inspected code. |
| NV-04 | v2 import expansion | Nine-sheet `KALLAH_Customer_Onboarding_v2.xlsx` and `KALLAH_Import_Schema_Mapping_v2.xlsx` are design drafts, incompatible with current eight-sheet code. Approvals/mappings/field validation remain pending. |
| NV-05 | Data export/history/retention | Exactly which sensitive fields are exportable, retention period, and audit-history contract were not finalized; avoid inventing table/schema or legal promises. |
| NV-06 | Backup and restore contract | Encryption format, key recovery, file location, restore acceptance, and handling of pending sync events require separate authorization and technical design. |
| NV-07 | License/device mutation API | Existing activation/status and SystemSync reads were inspected; no approved in-POS backend action for device reassignment, license rotation, or admin license changes verified. |
| NV-08 | Full conversation/doc references | No existing `Functional Expectation.md` file was found in inspected `v1.0.1` tree. Complete verbatim transcripts/links for all fourteen other module conversations were not directly available; project-level summaries and three implemented modules were cross-checked. |
| NV-09 | Business settings ownership | Shop/branch profile editing belongs to Branches, receipts/printers to Admin, products/HSN to Inventory; final ownership for invoice default and finance calendar needs explicit policy approval. |
| NV-10 | Credit & Dues integration | Credit/Dues module discussed separately but absent from 15 direct feature folders at inspected commit; do not introduce credit keys or files until module owner and registry are approved. |

## F. Source References and Verification Scope

### Verified current repository files (read-only, commit-pinned)

- [`lib/features/administration/administration_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/administration_page.dart) — seven tabs, Admin-only Template 04, fixed Overview-first order.
- [`lib/features/administration/overview_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/overview_page.dart) — six quick-access cards, no metrics.
- [`lib/features/administration/data_management_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/data_management_page.dart) — existing Import page delegation.
- [`lib/features/administration/data_import_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/data_import_page.dart) — XLSX/CSV UI, sample, preview, commit and permission messaging.
- [`lib/features/administration/data_import_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/data_import_service.dart) — eight v1 import datasets, plan check, local Owner/Manager verification, atomic writes.
- [`lib/features/administration/access_security_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/access_security_page.dart) — placeholder only.
- [`lib/features/administration/license_devices_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/license_devices_page.dart) — placeholder only.
- [`lib/features/administration/business_settings_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/business_settings_page.dart) — placeholder only.
- [`lib/features/administration/backup_sync_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/backup_sync_page.dart) — placeholder only.
- [`lib/features/administration/system_maintenance_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/features/administration/system_maintenance_page.dart) — placeholder only.
- [`lib/core/database/Data Inject/Modules/Administration.json`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/core/database/Data%20Inject/Modules/Administration.json) — module id `administration`.
- [`lib/core/database/app_database.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/core/database/app_database.dart) — local system module/feature config, roster and plan interfaces.
- [`lib/core/common/app_data_provider.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/core/common/app_data_provider.dart) — read modules, features, plan and roster.
- [`lib/core/common/sync_engine.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/core/common/sync_engine.dart) — business sync.
- [`lib/core/system_sync/system_sync.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/core/system_sync/system_sync.dart) — hourly system catalog/plan/notices flow.
- [`lib/activation/activation_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/activation/activation_service.dart) — activation and authorized recovery interfaces.
- [`lib/ui_kit/sub_module_navigation.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/ui_kit/sub_module_navigation.dart) — navigation, scroll, idle visibility.
- [`lib/app.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/fcaad743b951cda79839e64cc70890cfa271e9e1/lib/app.dart) — Admin module routing.
- lib/features/inventory/inventory_page.dart and inventory_service.dart — existing Inventory service reuses import.
- lib/features/sales/sales_page.dart, sales_bulk_import_page.dart and sales_service.dart — Sales owns historical invoice import.
- lib/features/orders/orders_page.dart and orders_service.dart — Orders owns orders/tables.
- .ai/AGENT_RULES.md; .ai/PROJECT_CONTEXT.md — approved structure, implementation history and strict maintenance.

### Related project discussions (available history; no fabricated conversation links)

- Administration overview / seven direct Dart submodule pages / Admin-only Template 04 — discussed in this KALLAH POS project; direct canonical chat URL not verified in the inspected source.
- Administration v1 bulk import Owner/Manager, locally cached plan limits, branch roster and eight-sheet importer — discussed in this KALLAH POS project; direct canonical chat URL not verified in the inspected source.
- Shared Sub Module Template: Overview first, active-tab scroll, auto-hide on idle, title clipping fix — discussed in this KALLAH POS project; direct canonical chat URL not verified in the inspected source.
- System Sync: authoritative module/feature catalog from hosting into local SQLite with separate business sync — discussed in this KALLAH POS project; direct canonical chat URL not verified in the inspected source.
- Sales & Billing, Inventory & Stock, Orders & Tables implementation and bulk import ownership — discussed in this KALLAH POS project; direct canonical chat URL not verified in the inspected source.
- Customers, Suppliers, Employees, Branches, Cash Handling, Expenses, Purchase, Returns & Refunds, Assets & Maintenance and Reports & Analytics module outlines — discussed in this KALLAH POS project; direct canonical chat URL not verified in the inspected source.
- Dashboard strict single-branch scope; Credit & Dues separation from Sales and Purchase — discussed in this KALLAH POS project; direct canonical chat URL not verified in the inspected source.

### Related draft documents (verified by file search; not live implementation)

- `KALLAH_Customer_Onboarding_v2.xlsx`: 9 data-entry sheets, marked draft/not upload-ready for v1 importer; full application mapping still requires approval.
- `KALLAH_Import_Schema_Mapping_v2.xlsx`: draft reconciliation of v2 workbook and current import service; **not** evidence of a deployed importer or live hosting structure.

### Coverage / counts

- **Submodules:** 7.
- **Canonical Administration functions in §B:** 49 (`Implemented` 12; `Proposed` 30; `Future` 7).
- **Cross-module dependency entries in §C:** 31.
- **Open/Needs Verification references in §E:** 10.
- **Verified file edits:** none in remote repo; this is an offline single-file documentation draft. No code, schema, API, feature state, commit or push.
