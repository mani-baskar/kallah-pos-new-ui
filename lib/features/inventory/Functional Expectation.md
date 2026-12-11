# KALLAH POS — Inventory & Stock Module Functional Expectation

**Repository:** `mani-baskar/App_Kallah_POS`  
**Branch:** `v1.0.1`  
**File:** `lib/features/inventory/Functional Expectation.md`  
**Reviewed:** 21 November 2026  
**Document purpose:** Functional and ownership reference only. This document does not approve code, database, feature-configuration, API or folder changes.

## A. Module Overview

**Module:** Inventory & Stock  
**Verified module ID:** `inventory`  
**Approved submodules:** 7  
**Objective:** Manage product/category/unit references, active-branch pricing, local stock balances, physical counts, ledger history and replenishment alerts. Do not duplicate Purchase Orders, Sales invoices, returns/refunds, supplier profiles, credit settlements, inter-branch transfer requests, Dashboard assembly or Reports exports.

**Existing application state:** The seven Inventory Dart submodule pages are connected from `InventoryPage` through the shared Template 03 `UiSubModuleStyle.iconLabelTabs` UI. Data comes from `InventoryService` and the device's activated encrypted local SQLite. A long press can reorder tabs and `ui.inventory.tabs` persists the presentation order. The old temporary WhatsApp test now belongs to the developer Test gallery and is not an Inventory function.

### Seven submodule definitions

| # | Submodule | Dart file | UI tab ID | Proposed submodule visibility key | Source status |
| --- | --- | --- | --- | --- | --- |
| 01 | Overview | `inventory_overview_page.dart` | `overview` | `inventory.overview` | Implemented page |
| 02 | Products | `inventory_products_page.dart` | `products` | `inventory.products` | Implemented page |
| 03 | Categories & Units | `inventory_categories_units_page.dart` | `categories` | `inventory.categories_units` | Implemented page |
| 04 | Stock Balance | `inventory_stock_balance_page.dart` | `balance` | `inventory.stock_balance` | Implemented page |
| 05 | Stock Count & Adjustment | `inventory_count_adjustment_page.dart` | `count` | `inventory.count_adjust` | Implemented page |
| 06 | Stock Ledger | `inventory_stock_ledger_page.dart` | `ledger` | `inventory.stock_ledger` | Implemented page |
| 07 | Reorder & Alerts | `inventory_reorder_alerts_page.dart` | `alerts` | `inventory.reorder_alerts` | Implemented page |

### Status definition

- **Implemented:** The specific underlying UI or shared service operation is observable in the inspected branch source. This does **not** prove that the proposed canonical feature key is present in the live catalog, enforced everywhere, runtime-tested or deployed to devices.
- **Proposed:** Expected user-facing behavior, permission contract or integration has not been verified end to end.
- **Future:** Deferred capability requiring separate approved scope, compatibility rules and integration.
- **Needs Verification:** Source, deployed feature code, conflicting contract, runtime evidence or complete related conversation could not be confirmed.

### Canonical keys and mandatory visibility

1. **Module:** the existing local SQLite modules configuration is authoritative after activation. Module ID `inventory` with `0` must be hidden and denied; `1` means eligible for further authorization, not unconditional access.
2. **Submodule:** proposed local features settings `inventory.<submodule>` with `0` must remove the tab, quick link, menu entry and deep-link target. A value of `1` still requires role, device, plan and current-branch policy.
3. **Function:** one canonical dot-separated lowercase snake_case key `inventory.<submodule>.<function>` owns all button, option, context menu, chart/card, shortcut, gesture and consumer entry visibility. A `0` hides/disables every such entry. Consumers do not define alias feature keys for the same business operation.
4. **Direct invocation:** always recheck effective local module, submodule, function, actor/device, plan and branch access in the owning operation; reject with a role-restriction or plan-upgrade message where appropriate, without partial business writes.
5. **Runtime gap:** approved tab IDs are short identifiers (such as `balance` and `count`), not proof of hosted feature codes. Existing Inventory screens do not yet perform complete canonical feature-by-feature visibility checks. This document proposes effective `inventory.*` keys and does not claim that they are currently deployed.
6. **Dynamic catalog:** centrally managed feature groups and codes are replicated into the current activated branch's local configuration even if disabled; effective enabled status determines visible access, never whether the catalog row exists. Credit is an example of a new recognized group that may exist locally without a dedicated Dart module page.
7. **Single branch:** EVERY Inventory/business view and operation is limited to the authorized active `branch_id` and tenant. Other branches' stock, prices, people, finances, sales and operational details must not be shown or imported. A future addressed Branches-owned transfer handoff is the only narrow exception; it must not turn POS into an all-branches application.
8. **Offline-first:** all business calculations, reads and writes are local encrypted SQLite work. Hosting is used only for authorized backup, synchronization and centrally managed configuration distribution; it does not execute live POS stock decisions.
9. **Reuse:** Admin owns generic Excel/CSV import, role/plan controls and printer settings. Inventory owns product data and stock effects. Sales, Purchase, Returns and Branches own their respective business document/transfer lifecycle and may invoke one Inventory stock-movement contract only when approved.

### Verified implementation decisions

| Decision | Current behavior | Status |
| --- | --- | --- |
| Module navigation | Seven independent Inventory screens; Template 03; local tab reorder preference. | Implemented |
| Product masters | Product/category/unit editing and branch price/reorder settings reuse existing DataImportService validation, access and quotas. | Implemented |
| Stock quantity | Current branch balance is calculated from recorded signed movements; no independent editable stock total is displayed. | Implemented |
| Physical adjustment | Counted quantity minus recorded balance creates a reasoned signed adjustment; equal count creates no event. | Implemented |
| Stock Ledger | Read-only recent 200 movements with reason filters; complete history paging/source drill-down not present. | Implemented |
| Reorder | Local low/out alerts and simple minimum-gap suggestion; no Purchase Order creation. | Implemented |
| Granular function visibility | Effective feature key must hide both UI and direct business execution; not yet integrated in Inventory pages. | Proposed |
| Cross-module postings | Shared stock-once contracts for receipts/returns/transfers and centralized sale stock posting need owner integration. | Future |

## B. Submodule Functional Tables

Rows use the owning module's canonical key. Reusing the same function in another module does not create a second key. `Implemented` labels refer to observed underlying behavior only; per-key gate deployment remains `Needs Verification`.

### 1. Overview

**Purpose:** Summarize current-branch inventory conditions and offer navigation to Inventory operations, not a replacement for the global Dashboard or advanced Reports.

**Displayed items:** Inventory overview heading, four KPI cards, last six local movement previews, contextual messages, and Template 03 tab navigation.

**Submodule visibility key:** `inventory.overview` (proposed; runtime gating Needs Verification). **Current tab ID:** `overview`. **Existing page:** `lib/features/inventory/inventory_overview_page.dart`.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Inventory overview workspace, Template 03 tab navigation & persisted tab order | Intention: Provide the active-branch Inventory landing screen and customizable seven-tab navigation shell. Covers loading InventorySnapshot with empty/error states, synchronized tap/swipe Template 03 tabs, long-press tab reordering, and persisting tab order via ui.inventory.tabs. | `inventory.overview.open` | Inventory & Stock / Overview | Inventory; Home navigation; All Inventory submodules | InventoryPage → InventoryService.load → InventorySnapshot → Overview UI. | Implemented |
| Product count | Intention: Count active product masters in the loaded tenant catalog. Covers: distinguish them from branch-stocked products (InventorySnapshot.products → count KPI). | `inventory.overview.product_count` | Inventory & Stock / Overview | Inventory; Dashboard | InventorySnapshot.products → count KPI. | Implemented |
| Estimated stock value | Intention: Display current-branch stock quantity multiplied by saved cost price. Covers: label this an estimate, not accounting profit (InventorySnapshot.stocked + current branch costs → value KPI). | `inventory.overview.stock_valuation` | Inventory & Stock / Overview | Inventory; Dashboard; Reports | InventorySnapshot.stocked + current branch costs → value KPI. | Implemented |
| Low-stock count | Intention: Count positive-stock items at or below their positive configured minimum Covers: Current branch quantities + reorder threshold → low count KPI. | `inventory.overview.low_stock_count` | Inventory & Stock / Overview | Inventory; Dashboard; Branches | Current branch quantities + reorder threshold → low count KPI. | Implemented |
| Out-of-stock count | Intention: Count stocked items with zero or negative on-hand quantity Covers: Current branch quantity → out count KPI. | `inventory.overview.out_of_stock_count` | Inventory & Stock / Overview | Inventory; Dashboard; Purchase | Current branch quantity → out count KPI. | Implemented |
| Recent stock activity | Intention: Show the six most recent loaded branch movements, with item, reason and signed quantity Covers: InventorySnapshot.movements → read-only recent activity cards. | `inventory.overview.recent_activity` | Inventory & Stock / Overview | Inventory; Dashboard | InventorySnapshot.movements → read-only recent activity cards. | Implemented |
| Active branch badge, permission-filtered KPI cards & recent activity date filter | Intention: Enforce single-branch context and feature/role visibility on Inventory overview cards. Covers displaying the non-switchable activated branch name/code, hiding unauthorized KPI tiles or links, and filtering the recent movement preview by local date window. | `inventory.overview.permission_filtered_cards` | Inventory & Stock / Overview | Inventory; Branches; Dashboard; Reports | Local effective module/feature policy + role/plan → gated cards and links. | Proposed |

### 2. Products

**Purpose:** Maintain product identity, classification, barcode text, branch prices and thresholds, reusing Administration Data Import for validated local writes.

**Displayed items:** Search input, product cards, Add button, Edit product and Price / reorder level actions, product dialog and branch-pricing dialog.

**Submodule visibility key:** `inventory.products` (proposed; runtime gating Needs Verification). **Current tab ID:** `products`. **Existing page:** `lib/features/inventory/inventory_products_page.dart`.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Product directory, name/code/barcode search & branch pricing summary cards | Intention: Browse and filter the product catalog with active-branch commercial metadata. Covers listing active product masters, searching by local name, product code, or barcode substring, and displaying assigned category, unit, barcode, and branch selling/cost prices. | `inventory.products.list_products` | Inventory & Stock / Products | Inventory; Sales; Purchase; Suppliers | InventorySnapshot.products → list cards. | Implemented |
| Product lookup contract | Intention: Expose one reusable product identity/category/unit selection contract to consumers rather than copied masters Covers: Inventory-owned lookup → consumer selection; reusable cross-module contract pending. | `inventory.products.product_lookup` | Inventory & Stock / Products | Sales; Orders; Purchase; Suppliers | Inventory-owned lookup → consumer selection; reusable cross-module contract pending. | Proposed |
| Create & edit product master, category/unit/barcode assignment & uniqueness/access guard | Intention: Maintain validated product master records using shared Administration import authorization and quota rules. Covers creating and updating products, assigning active categories and units, capturing unique barcode/QR text, and enforcing Owner/Manager device and plan-limit checks. | `inventory.products.create_product` | Inventory & Stock / Products | Inventory; Administration; Sales; Purchase; Reports | Product dialog → InventoryService.saveMaster → DataImportService.commit. | Implemented |
| Branch selling price, minimum reorder threshold & one-time opening stock setup | Intention: Configure branch-specific commercial pricing, alert thresholds, and initial stock balance. Covers updating the active branch selling price and minimum reorder level and recording a one-time opening stock movement (blocked once prior movements exist). | `inventory.products.selling_price` | Inventory & Stock / Products | Inventory; Sales; Reports; Purchase; Dashboard; Administration Data Management | Price dialog → existing local import transaction → updated branch price. | Implemented |
| Branch cost price | Intention: Maintain the currently recorded branch cost for stock-value estimates. Covers: do not replace supplier quotes (Price dialog → local branch commercial values). | `inventory.products.cost_price` | Inventory & Stock / Products | Inventory; Purchase; Reports | Price dialog → local branch commercial values. | Implemented |
| Product activation lifecycle, barcode/shelf label printing & camera/USB scanner lookup | Intention: Support product deactivation, shelf/barcode label printing, and hardware scanner resolution. Covers soft-deactivating/reactivating products while preserving historical transactions, printing barcode labels via Admin printer profiles, and resolving camera/USB scanner input. | `inventory.products.product_lifecycle` | Inventory & Stock / Products | Inventory; Sales; Purchase; Administration | Approved lifecycle decision → local eligible product status → consumers. | Future |

### 3. Categories & Units

**Purpose:** Provide reusable product categories and units while keeping unit conversions, hierarchy editing and precision policy distinct from the currently implemented simple code/name editor.

**Displayed items:** Categories list and add/edit buttons; Units list and add/edit buttons; unit precision caption and unsupported-feature explanation.

**Submodule visibility key:** `inventory.categories_units` (proposed; runtime gating Needs Verification). **Current tab ID:** `categories`. **Existing page:** `lib/features/inventory/inventory_categories_units_page.dart`.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Product category directory, create/edit category & active category filter | Intention: Manage reusable product categories for the catalog. Covers listing active category codes and names, creating new categories or renaming existing ones (preserving stable codes) via shared import validation, and supplying active category choices to product forms. | `inventory.categories_units.list_categories` | Inventory & Stock / Categories & Units | Inventory; Sales; Reports; Administration; Inventory Products | InventorySnapshot.categories → category list. | Implemented |
| Measurement unit directory, create/edit unit & stored precision display | Intention: Manage product measurement units and display quantity precision metadata. Covers listing active unit codes/names, creating or renaming units through shared import validation, and displaying read-only unit precision metadata. | `inventory.categories_units.list_units` | Inventory & Stock / Categories & Units | Inventory; Sales; Purchase; Administration | InventorySnapshot.units → unit list. | Implemented |
| Cross-module category/unit lookup, unit precision enforcement & Admin import handoff | Intention: Expose canonical category/unit definitions and precision validation across modules and link to bulk onboarding. Covers supplying category/unit selectors to Sales/Orders/Purchase/Suppliers, enforcing unit decimal precision on quantities, and navigating to Admin Data Import. | `inventory.categories_units.master_lookup` | Inventory & Stock / Categories & Units | Sales; Orders; Purchase; Suppliers; Inventory; Returns; Administration | Inventory-owned selector contract → consumer form. | Proposed |
| Nested category hierarchy & pack-to-base unit conversion rules | Intention: Support multi-level category trees and deterministic pack-to-base unit conversions. Covers managing cycle-free parent/child categories and converting supplier pack units to base inventory units with consistent rounding. | `inventory.categories_units.unit_conversion` | Inventory & Stock / Categories & Units | Inventory; Sales; Reports; Suppliers; Purchase | Approved conversion policy → common quantity conversion. | Future |

### 4. Stock Balance

**Purpose:** Read the current branch's on-hand balance from accepted movements and provide fast availability filters without adding an editable independent stock counter.

**Displayed items:** Stock item search, All/In stock/Low/Out chips, recorded quantity, unit, stored branch cost/sell price, minimum level and status.

**Submodule visibility key:** `inventory.stock_balance` (proposed; runtime gating Needs Verification). **Current tab ID:** `balance`. **Existing page:** `lib/features/inventory/inventory_stock_balance_page.dart`.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Stock Balance workspace, status chip filters (In/Low/Out), search & branch price/min display | Intention: Inspect active-branch stocked items and filter by availability status. Covers listing branch-priced products (excluding unpriced masters), searching by name/code/barcode, filtering by All/In-stock/Low-stock/Out-of-stock chips, and displaying branch sell/cost prices and minimum levels. | `inventory.stock_balance.open` | Inventory & Stock / Stock Balance | Inventory; Sales; Purchase; Dashboard; Administration | InventorySnapshot.stocked → Stock Balance page. | Implemented |
| On-hand quantity | Intention: Calculate local balance from accepted signed movements, never from another branch's operational activity Covers: Current branch movements → InventorySnapshot balance. | `inventory.stock_balance.on_hand_quantity` | Inventory & Stock / Stock Balance | Inventory; Sales; Purchase; Returns; Reports | Current branch movements → InventorySnapshot balance. | Implemented |
| Sale availability policy | Intention: Use an approved sellability and stock rule during Sales posting, accounting for stale data and permitted negative stock Covers: Authorized local balance policy → Sales transaction validation. | `inventory.stock_balance.sale_availability_check` | Inventory & Stock / Stock Balance | Sales & Billing; Orders | Authorized local balance policy → Sales transaction validation. | Proposed |
| Negative-stock attention | Intention: Flag unexpected negative balances and open an authorized investigation instead of quietly correcting them Covers: Negative balance detection → actionable review. | `inventory.stock_balance.negative_balance_attention` | Inventory & Stock / Stock Balance | Inventory; Reports | Negative balance detection → actionable review. | Proposed |
| Available-to-transfer validation | Intention: Check the authorized source branch's available units for a Branches Stock Transfer request only Covers: Current branch availability → guarded transfer draft validation. | `inventory.stock_balance.available_to_transfer` | Inventory & Stock / Stock Balance | Branches / Stock Transfer | Current branch availability → guarded transfer draft validation. | Future |
| Reserved versus sellable | Intention: Distinguish on hand, order-reserved, committed and available-to-sell after a reservation policy is approved Covers: Local order commitments + inventory movements → availability. | `inventory.stock_balance.reserved_available_quantity` | Inventory & Stock / Stock Balance | Orders; Sales; Branches | Local order commitments + inventory movements → availability. | Future |

### 5. Stock Count & Adjustment

**Purpose:** Allow a permitted actor to reconcile a physical count with recorded quantity by posting only an explained signed difference and retaining earlier ledger history.

**Displayed items:** Product dropdown, current recorded balance, counted quantity, reason input, Confirm count & adjust action and local success/error feedback.

**Submodule visibility key:** `inventory.count_adjust` (proposed; runtime gating Needs Verification). **Current tab ID:** `count`. **Existing page:** `lib/features/inventory/inventory_count_adjustment_page.dart`.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Physical stock count & reasoned delta adjustment workflow | Intention: Reconcile physical branch stock counts against ledger-derived balances by posting only an explained signed difference. Covers selecting a branch-priced product, viewing recorded balance, validating nonnegative fixed-point physical count and mandatory reason, verifying Owner/Manager device access, skipping write on zero delta, and committing the atomic adjustment. | `inventory.count_adjust.post_adjustment` | Inventory & Stock / Stock Count & Adjustment | Inventory; Administration; Reports; Dashboard | Authorized service call → local atomic movement → snapshot refresh. | Implemented |
| Atomic count concurrency/permission recheck & multi-person cycle-count approval | Intention: Prevent stale concurrent count overwrites and support scheduled cycle-count approvals. Covers revalidating latest balance and permissions atomically at commit time and supporting scheduled cycle counts, damage/wastage reasons, and supervisor approvals. | `inventory.count_adjust.concurrency_and_permission_review` | Inventory & Stock / Stock Count & Adjustment | Inventory; Administration; Sync; Employees; Reports | One guarded local operation → recheck policy and balance → commit or request recount. | Proposed |

### 6. Stock Ledger

**Purpose:** Own the stock movement history contract and expose traceability, with other modules remaining owners of their business documents.

**Displayed items:** Last 200 branch movements, reason filter, item identity, timestamp, optional notes, signed quantity and unit.

**Submodule visibility key:** `inventory.stock_ledger` (proposed; runtime gating Needs Verification). **Current tab ID:** `ledger`. **Existing page:** `lib/features/inventory/inventory_stock_ledger_page.dart`.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Stock Ledger movement list, reason filter, signed quantities & opening-stock trace | Intention: Provide chronological audit traceability of active-branch stock movements. Covers listing the latest 200 branch movements newest-first, filtering by reason (opening, purchase, sale, adjustment, return), and displaying formatted signed quantities, notes, and opening-stock events. | `inventory.stock_ledger.recent_movements` | Inventory & Stock / Stock Ledger | Inventory; Dashboard; Reports; Sales; Purchase; Returns; Administration | InventorySnapshot.movements → ledger list. | Implemented |
| Canonical sale stock posting | Intention: Provide a unified once-only Inventory movement contract consumed by Sales posting. Covers: do not duplicate invoice posting (Sales-approved posted bill → Inventory movement; current Sales service writes events directly). | `inventory.stock_ledger.record_sale_post` | Inventory & Stock / Stock Ledger | Sales & Billing | Sales-approved posted bill → Inventory movement; current Sales service writes events directly. | Proposed |
| Accepted goods receipt | Intention: Increase stock only after Purchase-owned goods receipt approval, not on a supplier dispatch claim Covers: Accepted Purchase receiving → Inventory inward event. | `inventory.stock_ledger.record_purchase_receipt` | Inventory & Stock / Stock Ledger | Purchase; Suppliers | Accepted Purchase receiving → Inventory inward event. | Future |
| Sale return acceptance | Intention: Restock only when Returns approves a sellable physical return. Covers: damaged items need a separate approved treatment (Approved sale return → Inventory inward event). | `inventory.stock_ledger.record_sale_return` | Inventory & Stock / Stock Ledger | Returns & Refunds; Sales | Approved sale return → Inventory inward event. | Future |
| Purchase return dispatch | Intention: Decrease stock only after a supplier-return dispatch is authorized and physically completed Covers: Approved purchase return → Inventory outward event. | `inventory.stock_ledger.record_purchase_return` | Inventory & Stock / Stock Ledger | Returns & Refunds; Purchase | Approved purchase return → Inventory outward event. | Future |
| Transfer dispatch movement | Intention: Decrease stock only for a Branches-approved transfer outbound from this active branch Covers: Approved local source dispatch → Inventory outward event. | `inventory.stock_ledger.record_transfer_out` | Inventory & Stock / Stock Ledger | Branches / Stock Transfer | Approved local source dispatch → Inventory outward event. | Future |
| Transfer receipt movement | Intention: Increase only the receiving active branch's stock on authorized addressed receipt Covers: Approved addressed receiving acknowledgement → Inventory inward event. | `inventory.stock_ledger.record_transfer_in` | Inventory & Stock / Stock Ledger | Branches / Stock Transfer | Approved addressed receiving acknowledgement → Inventory inward event. | Future |
| Source-document drill-down, full ledger pagination & Reports export handoff | Intention: Navigate from ledger movements to originating business documents and browse/export complete movement history. Covers permission-gated drill-down to owning Sale/Purchase/Return/Transfer records, paginating beyond 200 events, and delegating exports to Reports & Analytics. | `inventory.stock_ledger.open_source_document` | Inventory & Stock / Stock Ledger | Sales; Purchase; Returns; Branches; Reports & Analytics | Ledger event → owning document view. | Future |
| Idempotent posting | Intention: Prevent replay of the same movement source or retry, and use explicit compensation for later reversals Covers: Stable event identity + local atomic posting → once-only balance effect. | `inventory.stock_ledger.idempotent_posting` | Inventory & Stock / Stock Ledger | Sales; Purchase; Returns; Branches; Sync | Stable event identity + local atomic posting → once-only balance effect. | Future |

### 7. Reorder & Alerts

**Purpose:** Present simple current-branch low/out-stock alerts and suggestions while Purchase owns purchase planning/orders and Suppliers owns quoted supplier offers.

**Displayed items:** Alert cards sorted by current quantity, min/current levels, suggested top-up, no-alert empty card and guidance to adjust product thresholds.

**Submodule visibility key:** `inventory.reorder_alerts` (proposed; runtime gating Needs Verification). **Current tab ID:** `alerts`. **Existing page:** `lib/features/inventory/inventory_reorder_alerts_page.dart`.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Reorder & Alerts workspace, low/out-of-stock detection, urgency sort & suggested top-up | Intention: Surface active-branch low-stock and stockout alerts ordered by urgency with suggested replenishment gaps. Covers flagging items at/below zero or configured minimum threshold, sorting lowest balances first, computing minimum-minus-current top-up suggestions, and providing the reusable branch low-stock summary. | `inventory.reorder_alerts.low_stock_summary` | Inventory & Stock / Reorder & Alerts | Inventory; Dashboard; Branches; Purchase; Purchase Planning | Stock balance and positive minimum → local low-stock state; consumer links not yet verified. | Implemented |
| Threshold editor handoff, Dashboard alert drill-down & minimum/negative-stock policy | Intention: Connect stock alerts to product threshold configuration and Dashboard navigation under consistent alert rules. Covers opening the Products minimum-level editor from an alert, routing Dashboard low-stock cards to Reorder & Alerts, and defining zero-minimum/negative-balance alert rules. | `inventory.reorder_alerts.edit_threshold_handoff` | Inventory & Stock / Reorder & Alerts | Inventory / Products; Dashboard; Inventory; Purchase; Reports | Selected alert → authorized Products price/minimum editor. | Proposed |
| Purchase Planning replenishment handoff, supplier offer context & alert notification rules | Intention: Hand off suggested replenishment quantities to Purchase Planning with Supplier catalog context and local notifications. Covers passing top-up suggestions to Purchase request drafts, previewing Supplier-owned quote/lead-time/MOQ data, and configuring local alert notification rules. | `inventory.reorder_alerts.purchase_replenishment_handoff` | Inventory & Stock / Reorder & Alerts | Purchase; Suppliers; Administration; Dashboard | Inventory suggestion → Purchase-owned draft flow. | Future |

## C. Cross-Module Dependency Matrix

Inventory-owned functions use the same canonical key in every consumer. External functions keep their owner namespace; referenced external keys that have not been verified against the hosted catalog are provisional. **Future Integration** means the owner-to-consumer link is not claimed as active.

| Function Key | Owner | Consumers | Expected interaction |
| --- | --- | --- | --- |
| `inventory.overview.stock_valuation` | Inventory / Overview | Dashboard; Reports & Analytics | Show current-branch estimated cost value; Reports owns advanced valuation analysis. |
| `inventory.overview.low_stock_count` | Inventory / Overview | Dashboard; Branches | Display only authorized current-branch low-stock counts. |
| `inventory.overview.out_of_stock_count` | Inventory / Overview | Dashboard; Purchase | Provide stockout summary; Purchase decides sourcing actions. |
| `inventory.products.product_lookup` | Inventory / Products | Sales; Orders; Purchase; Suppliers | Use one product identity and unit lookup, never duplicate product masters. |
| `inventory.products.create_product` | Inventory / Products | Administration; Sales | Use the same barcode validation for import and product forms. |
| `inventory.products.selling_price` | Inventory / Products | Sales & Billing; Administration / Data Management | Read the current-branch selling price; Sales owns posted invoice snapshots. Admin-owned importer writes initial inventory event through the validated existing pathway. |
| `inventory.products.cost_price` | Inventory / Products | Purchase; Reports & Analytics | Use saved cost for Inventory estimates, distinct from supplier offers and accounting policies. |
| `inventory.categories_units.master_lookup` | Inventory / Categories & Units | Sales; Orders; Purchase; Suppliers; Returns | Provide shared categories/units for item selection. Apply one approved quantity precision policy across posting flows. |
| `inventory.stock_balance.on_hand_quantity` | Inventory / Stock Balance | Sales; Orders; Purchase; Returns; Dashboard; Reports | Share only active-branch balance; do not read other branches. |
| `inventory.stock_balance.sale_availability_check` | Inventory / Stock Balance | Sales & Billing; Orders & Tables | Validate sellability inside an authorized local Sales posting transaction. |
| `inventory.stock_balance.available_to_transfer` | Inventory / Stock Balance | Branches / Stock Transfer | Check source-branch available quantity without destination stock access. |
| `inventory.count_adjust.post_adjustment` | Inventory / Stock Count & Adjustment | Dashboard; Reports; Administration | Consume posted adjustment history, not a duplicate adjustment writer. |
| `inventory.stock_ledger.recent_movements` | Inventory / Stock Ledger | Dashboard; Reports | Reuse branch movements for read-only summaries/drill-down. |
| `inventory.stock_ledger.record_sale_post` | Inventory / Stock Ledger | Sales & Billing | Future central movement contract for Sales posted bills; currently Sales writes its own events. |
| `inventory.stock_ledger.record_purchase_receipt` | Inventory / Stock Ledger | Purchase Goods Receiving; Suppliers | Post inward only from accepted Purchase receipt, not Supplier dispatch. |
| `inventory.stock_ledger.record_sale_return` | Inventory / Stock Ledger | Returns & Refunds; Sales | Restock only after an authorized physical sale return. |
| `inventory.stock_ledger.record_purchase_return` | Inventory / Stock Ledger | Returns & Refunds; Purchase; Suppliers | Decrease stock after an approved supplier return dispatch. |
| `inventory.stock_ledger.record_transfer_out` | Inventory / Stock Ledger | Branches / Stock Transfer | Post this source branch's authorized outbound movement. |
| `inventory.stock_ledger.record_transfer_in` | Inventory / Stock Ledger | Branches / Stock Transfer | Post only this receiving branch's accepted addressed transfer. |
| `inventory.reorder_alerts.low_stock_summary` | Inventory / Reorder & Alerts | Dashboard; Branches; Purchase | Consume one local low-stock alert definition. |
| `inventory.reorder_alerts.purchase_replenishment_handoff` | Inventory / Reorder & Alerts | Purchase Planning | Offer suggestions; Purchase exclusively owns PO creation. |
| `admin.data_management.verify_import_access` | Administration / Data Management | Inventory Products; Categories & Units; Count & Adjust | Reuse existing device-linked role checks; final function gate must also be enforced. |
| `admin.data_management.open` | Administration / Data Management | Inventory; Customers; Suppliers; Employees | Reuse generic CSV/XLSX onboarding rather than add another Inventory uploader. |
| `admin.business_settings.barcode_printer_setup` | Administration / Business Settings | Inventory Products | Use centrally configured barcode printer; product identity stays Inventory-owned. |
| `suppliers.supplier_catalog.supplier_price` | Suppliers / Supplier Catalog | Purchase; Inventory Reorder & Alerts | Supplier cost offers are references; do not overwrite branch price automatically. |
| `branches.stock_transfer.confirm_dispatch` | Branches / Stock Transfer | Inventory Stock Ledger | Branches approves handoff; Inventory owns the local stock effect. |
| `branches.stock_transfer.confirm_receipt` | Branches / Stock Transfer | Inventory Stock Ledger | Branches accepts addressed goods; Inventory posts this branch's receipt. |
| `credit.supplier_dues.supplier_outstanding` | Credit & Dues / Customer Credits & Supplier Dues (provisional) | Suppliers; Purchase; Inventory planning (future) | Supplier payable information remains Credit-owned and is not an Inventory balance. |

### Cross-module workflow boundaries

- **Sales & Billing:** Sales owns bills, invoices, holds and payments. Current Sales posting deducts product stock locally, but the unified Inventory-owned posting service is still Proposed. Historical sales import must not deduct stock twice; service-only lines must not reduce stock.
- **Purchase:** Purchase owns planning, orders, receiving approval and invoices. Drafts, supplier dispatch notifications and unaccepted receipts must not increase Inventory stock.
- **Suppliers:** Suppliers owns partner identity, catalog offers, quotations, delivery coordination and performance. Supplier-originated auto-inward is Future and must require authenticated, branch-addressed, matched, idempotent local acceptance before any stock increase.
- **Returns & Refunds:** Returns owns return authorization, goods condition, refund/credit decisions; Inventory posts a stock movement only for physically authorized eligible stock.
- **Branches:** Branches owns source/destination transfer request lifecycle, approvals and discrepancies. Inventory reads only the local authorized branch; no live operational access to a different branch.
- **Credit & Dues:** Credit owns customer/supplier outstanding, ageing, collection and settlement confirmation. Inventory can consume a permitted procurement warning but must never modify credit balances.
- **Dashboard and Reports & Analytics:** Dashboard owns short branch KPI/alert presentation; Reports owns detailed analytics, variance, movement history and exports. They consume Inventory results, not duplicate Inventory business logic.
- **Administration and Employees:** Administration owns generic import, policy, devices and licensing; Employees owns staff/attendance/payroll. Adjustment actor attribution may refer to staff but remains Inventory's own stock action.
- **Orders, Cash Handling, Expenses and Assets & Maintenance:** Their business transactions and equipment lifecycle remain owned by those modules. Inventory data may be consumed only through approved current-branch read/stock contracts.

## D. Acceptance Criteria

1. The effective local `inventory` module status and actor/plan access determine visibility and direct-call authorization.
2. Every submodule/function key at `0` removes all its UI and consumer entry points and denies alternate/deep-link invocation before a business write.
3. All seven tabs keep stable identities, common UI Kit behavior, device-local long-press order persistence and no duplicate folder hierarchy.
4. Every stock/product operation respects the activated authorized current `branch_id`; other branches' operational data is never visible or writable.
5. Product, unit/category and branch-price edits reuse the existing Administration import validation, branch safety, access and plan limits.
6. Duplicate barcode conflicts and invalid/inactive master references are rejected with actionable feedback.
7. Stock balances derive only from accepted signed local movements; unpriced products are distinguished from locally stocked products.
8. Physical count validates nonnegative quantity and reason, posts only a signed difference and preserves all earlier stock history; zero difference produces no movement.
9. Before production approval of count/adjust, final policy and stale/concurrent count safety must be checked within the protected operation.
10. Overview KPIs are visibly current-branch summaries and current stock value is explicitly an estimate rather than profit or full accounting valuation.
11. Low/out alerts and top-up suggestions do not create POs or supplier payments; Purchase remains the owner of procurement documents.
12. Sales, Purchase, Returns and Branches cause stock movements only on their valid posted/approved physical event, at most once per approved source event.
13. Canonical product lookup, barcode validation, stock/alert functions are reused across consumers with one feature key and no duplicated business ownership.
14. Routine business reads/writes operate offline on encrypted local SQLite; hosting is restricted to backup, sync and policy distribution.
15. Test evidence distinguishes source inspection from Flutter analyzer/tests, Android/Windows device checks, effective feature-toggle checks and live integration acceptance.

## E. Open Decisions / Conflicts

| ID | Topic | Required verification or resolution |
| --- | --- | --- |
| NV-01 | Canonical deployed keys | Verify actual hosted feature codes and effective local submodule/function mappings; the inventory dot-separated keys are proposed contracts. |
| NV-02 | Runtime function visibility | Current Inventory pages do not enforce per-tab/per-function local visibility across every button, card, consumer entry and direct call. |
| NV-03 | Adjustment permission race | Existing count operation performs Administrator permission checking separately; confirm unified final transaction permission and stale-count rules. |
| NV-04 | Sales ledger ownership | Sales currently writes stock deductions inside its own transaction; central Inventory-owned once-only posting contract is not yet integrated. |
| NV-05 | Purchase receipts | Purchase Goods Receiving, partial receipt, mismatch handling and once-only Inventory stock-in integration need approval and verification. |
| NV-06 | Returns integration | Returns-owned approval, restock condition and supplier return outward movement contracts are unverified. |
| NV-07 | Credit module namespace | Credit feature group exists conceptually and locally as a module registry entry, but a dedicated feature folder and final credit function namespace are not verified. |
| NV-08 | Inter-branch transfer exception | The separately owned transfer envelope, authorization, idempotency and local handoff to Inventory are not finalized. |
| NV-09 | Unit/conversion policies | Unit-specific precision enforcement, pack conversion and category hierarchy modification are not delivered by the current simple editor. |
| NV-10 | Inventory alerts and valuation policy | Decide negative stock/valuation, zero thresholds, effective availability flags, costs, notification frequency and replenishment quantity policy. |
| NV-11 | Related documentation gaps | At review time, expected Functional Expectation documents for Assets, Cash, Dashboard, Expenses, Orders, Purchase, Reports, Returns and Sales were unavailable on the checked branch. |
| NV-12 | Runtime and business-sync testing | Flutter analyzer/test runs, device acceptance, effective feature-toggle behavior and live business synchronization were not performed in this documentation-only task. |
| NV-13 | Administration key namespace conflict | Administration document proposes admin.*, whereas related Branches text contains administration.*; final deployed canonical prefix requires verification. |
| NV-14 | Other conversation URLs | Complete transcripts and verified direct links for all referenced module conversations were not available; missing links must not be invented. |

**Conflict rule:** Preserve current approved behavior when owner documents or deployed feature namespaces differ. Resolve the source-of-truth owner and external key mapping explicitly; do not create duplicate visibility aliases or modify code based solely on this document.

## F. Source References

### Verified source and shared utilities

- [InventoryPage](./inventory_page.dart) and [InventoryService](./inventory_service.dart): seven approved tabs, active-branch snapshot and local adjustment behavior.
- [Overview](./inventory_overview_page.dart), [Products](./inventory_products_page.dart), [Categories and Units](./inventory_categories_units_page.dart), [Stock Balance](./inventory_stock_balance_page.dart), [Count and Adjustment](./inventory_count_adjustment_page.dart), [Stock Ledger](./inventory_stock_ledger_page.dart), [Reorder and Alerts](./inventory_reorder_alerts_page.dart): per-tab Dart implementation.
- [Inventory test source](../../../test/inventory_module_test.dart): authored tests; not evidence of executed runtime verification.
- [App routing](../../app.dart), [Shared UI Kit](../../ui_kit/sub_module_navigation.dart), [AppDataProvider](../../core/common/app_data_provider.dart), [Administration importer](../administration/data_import_service.dart), [SystemSync](../../core/system_sync/system_sync.dart): verified shared dependencies.
- [Inventory module metadata](../../core/database/Data%20Inject/Modules/Inventory%20%26%20Stock.json): stable initial module ID.
- [Agent rules](../../../.ai/AGENT_RULES.md), [Project context](../../../.ai/PROJECT_CONTEXT.md), [Folder structure guide](../../../docs/FOLDER_STRUCTURE_TAMIL.md): approval restrictions, module structure, and implementation history.

### Related Functional Expectation documents inspected

- [Administration](../administration/Functional%20Expectation.md), [Branches](../branches/Functional%20Expectation.md), [Suppliers](../suppliers/Functional%20Expectation.md), [Customers](../customers/Functional%20Expectation.md), [Employees](../employees/Functional%20Expectation.md). Their keys are cross-reference proposals, not proof of final hosted feature codes.

### Relevant project conversation topics

- Inventory & Stock Module Development: approved seven submodules, Template 03, implemented workflow and GitHub delivery in the current conversation.
- Administration, System Sync, Dashboard, Branches, Suppliers, Customers, Employees, Sales & Billing, Orders & Tables, Purchase, Reports & Analytics, Returns & Refunds, Cash Handling, Expenses, Assets & Maintenance, and Credit & Dues: related boundaries and planned integrations from available project context.
- Complete independent transcripts and verified direct URLs for every other module conversation were not available. Missing conversation links are marked Needs Verification, never invented.

## G. Coverage Summary

- **Submodules:** 7
- **Functional table entries:** 37
- **Cross-module dependency entries:** 28
- **Unresolved references / decisions:** 14
- **Delivery scope:** This Markdown file only. No implementation, feature configuration, schema, API or other repository file is changed by this documentation task.
