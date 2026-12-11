# KALLAH POS — Assets & Maintenance Module Functional Expectation

> **Repository:** `mani-baskar/App_Kallah_POS` · **Branch:** `v1.0.1`  
> **Document path:** `lib/features/assets/Functional Expectation.md`  
> **Research date:** 21 November 2026  
> **Scope:** Documentation and canonical feature-ownership reference only. This document does not authorize UI, Dart source, local/hosting database, API, system catalog, other-file or folder changes.

## A. Module Overview

**Module name:** Assets & Maintenance. **Verified existing module ID and canonical namespace:** `assets`. **Verified module folder:** `lib/features/assets/`. **Module visibility:** local activated `modules` configuration (`app_modules` in existing code), where 0 = hidden and 1 = visible. The bundled `lib/core/database/Data Inject/Modules/Assets & Maintenance.json` declares `id: "assets"`, title `Assets & Maintenance`, menu group `BUSINESS MANAGEMENT`, icon `handyman`, order 13 and `status: "enable"`. Bundled JSON is seed/preview metadata, **not** proof of local effective permission.

**Purpose:** Register and account for the physical lifecycle of durable store assets—grinders, refrigerators, ovens, AC units, computers, printers, furniture and other non-resale equipment—along with condition, custody, preventive/corrective maintenance, warranty/AMC, repair cost evidence, retirement and operational reminders. Prevent duplicated inventory, purchasing, expense, payment, employee, supplier, branch and reporting functions.

**Short description:** A simple, offline-first, Flutter/Dart module for Android and Windows, operating exclusively on the **single activated and authorized branch**. It must use existing shared UI/provider/local SQLCipher services when implementation is later approved, not create a second local database or additional service architecture by default.

**Total planned submodules:** **7**. **Implemented Assets-specific submodules:** **0**. **Planned Assets-owned functional entries:** **40**. **Cross-module dependency entries:** **33**. **Unresolved/Needs Verification items:** **20**.

**Verified implementation boundary (Implemented shared platform, not Assets business functionality):** The target branch contains `lib/features/assets/.gitkeep`; direct checks for the module's expected page/service file names and this expectation document found no Assets-specific implementation. `lib/app.dart` resolves the selected `assets` module through the generic `Module screen placeholder · functionality later` branch, while other implemented modules have explicit page routes. The activated local navigation is supplied through `AppDataProvider.read('modules')`; `AppDataProvider.read('features')` and `AppDatabase.readSystemFeatures()` exist. No Assets-specific tab, work-order flow, registration UI, runtime function gate or tested role access has been verified. The shared shell, module discovery and SQLite infrastructure are not counted as implemented Assets functions.

**Submodule inventory (fixed proposal order; Overview first):**

| # | Submodule | Proposed submodule visibility key | Displayed information | Assets-specific status |
| --- | --- | --- | --- | --- |
| 1 | Overview | `assets.overview` | Active branch label; total registered assets; working/under-repair/out-of-service counts; assigned asset count; maintenance due; expiring warranty/AMC; recent events; cost preview; owner-module shortcuts. | Proposed (no Assets-owned UI verified) |
| 2 | Asset Register | `assets.asset_register` | Asset cards; name/type; unique asset tag and serial/model; condition; installation/location; purchase reference; custodian; warranty badge; supporting media; QR code. | Proposed (no Assets-owned UI verified) |
| 3 | Maintenance | `assets.maintenance` | Fault queue; planned/overdue service; repair work orders; priority; technician/provider; parts evidence; labor and service charges; downtime; service timeline. | Proposed (no Assets-owned UI verified) |
| 4 | Asset Assignment | `assets.asset_assignment` | Current custodian; assigned/unassigned equipment; checkout/return history; asset condition checklist; within-branch location; transfer request and clearance status. | Proposed (no Assets-owned UI verified) |
| 5 | Warranty & AMC | `assets.warranty_amc` | Coverage dates and terms; coverage provider; warranty/AMC status; contract evidence; included services; claim history; expiry and renewal reminders. | Proposed (no Assets-owned UI verified) |
| 6 | Asset Lifecycle | `assets.asset_lifecycle` | Current condition; age/useful life; lifetime repair spend; total cost of ownership; repair-versus-replace guidance; proposed depreciation; disposition history. | Proposed (no Assets-owned UI verified) |
| 7 | Reports & Alerts | `assets.reports_alerts` | Service due/overdue queue; expiring warranties and AMC; out-of-service warnings; repeat failure/cost exceptions; alert acknowledgement; report drill-down. | Proposed (no Assets-owned UI verified) |

### Visibility, authorization and common architectural contract

1. The existing device-activated local SQLite module configuration is authoritative after activation. A module value of `0` hides Assets from every navigation entry, shortcut, menu and deep link; `1` makes it eligible for further checks, not automatically accessible.
2. The intended local `features` configuration provides submodule keys such as `assets.maintenance` and function keys such as `assets.maintenance.create_work_order`. A `0` at either level must hide/disable **all** associated buttons, menus, options, cards, charts, actions and entry points. No rendering, service call or imported intent can bypass effective role, plan, device, branch or per-function authorization. Unauthorized direct invocation must fail safely, optionally explaining a plan upgrade or access restriction. No unsupported feature is claimed implemented.
3. Every asset read, edit, summary, service event, cost source and alert must use the active `branch_id` resolved from authorized local device/activation identity. The app must not browse, query, sync into this branch view, report on, or infer another branch's assets, staff, finances or repairs. Cross-branch transfers are **Future Integration** only, requiring separately approved coordination and locally authorized handoffs.
4. All business decisions and writes are local-first via the existing approved SQLite/provider architecture, including durable local audit and eventual queued sync. Hosting may be used only for backup, synchronization and centrally managed configuration distribution, never as a mandatory real-time dependency for offline maintenance operations. Preserve separate system metadata sync versus business transaction sync.
5. Each business capability has exactly one owner and one canonical dot-separated lowercase snake_case key. An Assets overview or another module may display owner-produced data without cloning computations or posting side effects. A financial cost displayed in Assets, Expenses, Dashboard and Reports must retain its unique original source and recognized owner.
6. Distinguish capital acquisition, repair/service evidence, recognized operating cost, payable obligation and confirmed cash payout; never equate one with another. Inventory alone posts quantity changes; Employee owns staff lifecycle and payroll; Reports owns long-form analytics/export; Dashboard owns compact high-level KPI assembly.
7. Access and privacy requirements apply on both Android and Windows; use existing shared themes, tab navigation and provider contracts only after later implementation approval. Time-dependent maintenance/coverage behavior should use a consistent local IST business-date policy and preserve event timestamps without silently changing historical evidence.

## B. Submodule Functional Tables

### 1. Overview

**Purpose:** Provide a permission-safe, current-branch operational snapshot of owned equipment and maintenance attention items, not a general financial or multi-branch dashboard.  
**Displayed items:** Active branch label; total registered assets; working/under-repair/out-of-service counts; assigned asset count; maintenance due; expiring warranty/AMC; recent events; cost preview; owner-module shortcuts.  
**Submodule visibility key:** `assets.overview` (proposed; validate in locally effective feature catalog before runtime use). **Existing Assets implementation:** none verified.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Assets overview workspace & permission-gated navigation | Intention: Present the current-branch Assets & Maintenance landing view and role-filtered navigation. Covers opening the overview with loading/empty/error states, enforcing module/submodule/function/plan visibility, and linking to accessible Assets submodules. | `assets.overview.open` | Assets & Maintenance / Overview | Assets; Dashboard; All Assets submodules; Administration | Authorized active branch and asset-local summaries → read-only overview. | Proposed |
| Branch asset health | Intention: Expose working, attention-required and unavailable equipment health only for the activated branch. Covers: reuse this exact key in Branches (Local asset condition and service status → authorized branch health summary). | `assets.overview.branch_asset_health` | Assets & Maintenance / Overview | Assets; Branches; Dashboard | Local asset condition and service status → authorized branch health summary. | Proposed |
| Registered asset counts, condition breakdown & custody summary | Intention: Summarize active-branch equipment inventory by operational state and custody. Covers total active vs retired/disposed assets, condition cards (working, under repair, out of service, missing), currently assigned custodian counts, and unavailable downtime counts. | `assets.overview.asset_count` | Assets & Maintenance / Overview | Assets; Dashboard; Reports & Analytics; Employees; Orders & Tables | Current-branch asset register and lifecycle flags → summary count. | Proposed |
| Maintenance due summary | Intention: Show overdue and upcoming service counts derived from Maintenance-owned schedules Covers: Maintenance scheduling/due queue → number and permitted link. | `assets.overview.maintenance_due_summary` | Assets & Maintenance / Overview | Assets; Dashboard | Maintenance scheduling/due queue → number and permitted link. | Proposed |
| Coverage expiry alerts, recent events & lifecycle cost preview | Intention: Surface approaching warranty/AMC renewals, recent equipment events, and ownership cost preview. Covers expiring/expired coverage counts, recent registration/service/handover activity, and a read-only preview of total ownership cost. | `assets.overview.coverage_due_summary` | Assets & Maintenance / Overview | Assets; Dashboard | Warranty & AMC validity → branch-local summary. | Proposed |

### 2. Asset Register

**Purpose:** Maintain canonical physical equipment identity and evidence for capital and durable business assets; exclude stock-for-resale and consumables owned by Inventory.  
**Displayed items:** Asset cards; name/type; unique asset tag and serial/model; condition; installation/location; purchase reference; custodian; warranty badge; supporting media; QR code.  
**Submodule visibility key:** `assets.asset_register` (proposed; validate in locally effective feature catalog before runtime use). **Existing Assets implementation:** none verified.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Asset directory, search/filter, detail & history timeline | Intention: Browse and inspect durable branch equipment and its lifecycle chronology. Covers paginated active-branch asset listing, search by tag/name/model/serial/QR, filtering by category/location/condition/custody, detail view, and immutable event timeline. | `assets.asset_register.list_assets` | Assets & Maintenance / Asset Register | Assets; Administration; Maintenance; Reports & Analytics; All Assets submodules; Employees | Local active-branch asset master → directory. | Proposed |
| Register & edit asset, classification, location & duplicate guard | Intention: Create and maintain canonical physical equipment records distinct from resale Inventory stock. Covers registering durable assets, classifying equipment type, recording in-branch installation location, enforcing unique asset tags/serials, and auditing metadata edits. | `assets.asset_register.register_asset` | Assets & Maintenance / Asset Register | Assets; Purchase; Administration; Maintenance; Inventory; Branches | Validated equipment form and optional Purchase document reference → one asset identity. | Proposed |
| Purchase document reference | Intention: Link a Purchase-owned acquisition source or approved legacy purchase evidence. Covers: never create Purchase orders here (Purchase source identity/receipt and acquisition amount → read-only linked origin). | `assets.asset_register.purchase_reference` | Assets & Maintenance / Asset Register | Assets; Purchase; Expenses | Purchase source identity/receipt and acquisition amount → read-only linked origin. | Proposed |
| Supplier and service provider reference | Intention: Select an eligible Supplier-owned party or record an explicitly approved independent technician label. Covers: never duplicate supplier master edits (Supplier canonical identity → equipment/vendor association). | `assets.asset_register.supplier_reference` | Assets & Maintenance / Asset Register | Assets; Suppliers; Maintenance | Supplier canonical identity → equipment/vendor association. | Proposed |
| Asset QR tag generation, scanner lookup, evidence & export handoff | Intention: Support physical asset tagging, protected document attachments, and reporting export handoff. Covers generating non-sensitive QR/tag labels, resolving assets via scanner or manual code, attaching photos/manuals/invoices, and delegating register exports to Reports/Admin. | `assets.asset_register.qr_label` | Assets & Maintenance / Asset Register | Assets; Warranty & AMC; Administration; Maintenance; Reports & Analytics | Canonical asset identity → readable label/QR content. | Proposed |

### 3. Maintenance

**Purpose:** Own equipment fault, work order, service completion, preventive schedule, downtime and maintenance-source evidence, while delegating money and inventory movements to their owners.  
**Displayed items:** Fault queue; planned/overdue service; repair work orders; priority; technician/provider; parts evidence; labor and service charges; downtime; service timeline.  
**Submodule visibility key:** `assets.maintenance` (proposed; validate in locally effective feature catalog before runtime use). **Existing Assets implementation:** none verified.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Maintenance work queue, priority ordering & service history | Intention: Manage the active-branch maintenance queue and historical service timeline. Covers viewing open, scheduled, overdue, and completed jobs ordered by safety/operational priority and inspecting chronological corrective/preventive service history. | `assets.maintenance.open` | Assets & Maintenance / Maintenance | Assets; Dashboard; Warranty & AMC; Reports & Analytics | Current-branch work orders and schedules → work queue. | Proposed |
| Report fault | Intention: Record observed equipment failure, description, severity and reporter with a link to its canonical asset Covers: Authorized actor + selected asset + incident evidence → local fault. | `assets.maintenance.report_fault` | Assets & Maintenance / Maintenance | Assets; Employees; Orders & Tables | Authorized actor + selected asset + incident evidence → local fault. | Proposed |
| Repair work-order lifecycle, service log & completion inspection | Intention: Execute and document corrective or planned maintenance jobs from creation to verified closure. Covers creating asset-linked work orders, transitioning states (requested to completed/cancelled), logging diagnosis/labor notes, and requiring completion inspection before restoring availability. | `assets.maintenance.create_work_order` | Assets & Maintenance / Maintenance | Assets; Suppliers; Reports & Analytics; Employees | Maintenance request → validated branch-scoped job. | Proposed |
| Assign technician | Intention: Assign a branch-eligible employee or linked external service provider without modifying Employee/Supplier masters Covers: Verified local roster or supplier reference → service responsibility. | `assets.maintenance.assign_technician` | Assets & Maintenance / Maintenance | Assets; Employees; Suppliers | Verified local roster or supplier reference → service responsibility. | Proposed |
| Preventive maintenance schedule, due calculation & repeat-fault review | Intention: Automate recurring equipment servicing and flag chronic failures. Covers defining calendar/usage preventive plans, calculating next due dates in IST, generating deduplicated scheduled jobs, and flagging repeat faults for lifecycle review. | `assets.maintenance.preventive_plan` | Assets & Maintenance / Maintenance | Assets; Dashboard; Reports & Analytics; Lifecycle | Asset model/manual and manager policy → local preventive schedule. | Proposed |
| Spare-parts reference & Inventory consumption handoff | Intention: Record spare parts used in maintenance and delegate stock deduction to Inventory. Covers referencing Inventory-owned part identities on a work order and invoking Inventory's idempotent stock movement contract once upon consumption. | `assets.maintenance.parts_inventory_handoff` | Assets & Maintenance / Maintenance | Assets; Inventory; Purchase | Service part-use authorization → Inventory ledger owner → accepted movement reference. | Future |
| Capture maintenance charge evidence | Intention: Record technician labor, parts invoice and approved charge evidence as maintenance-source costs. Covers: do not recognize an expense or pay cash here (Service bill and charge breakdown → owner-linked cost source; Expenses decides recognition). | `assets.maintenance.maintenance_charge_source` | Assets & Maintenance / Maintenance | Assets; Expenses; Cash Handling | Service bill and charge breakdown → owner-linked cost source; Expenses decides recognition. | Proposed |
| Expense recognition handoff | Intention: Submit eligible finalized service charge source to `expenses.expense_entry.source_cost_link`. Covers: no second expense record (Approved service cost and source identity → future Expenses cross-owner recognition). | `assets.maintenance.expense_source_handoff` | Assets & Maintenance / Maintenance | Expenses; Reports & Analytics | Approved service cost and source identity → future Expenses cross-owner recognition. | Future |
| Downtime tracking | Intention: Record actual unavailable start/end and calculate elapsed downtime without treating service status as proof of complete outage Covers: Fault/return-to-service confirmations → measured unavailable interval. | `assets.maintenance.downtime_tracking` | Assets & Maintenance / Maintenance | Assets; Orders & Tables; Reports & Analytics | Fault/return-to-service confirmations → measured unavailable interval. | Proposed |

### 4. Asset Assignment

**Purpose:** Track physical custody, same-branch location and return evidence; link Employee offboarding to authoritative asset clearance without editing staff master data.  
**Displayed items:** Current custodian; assigned/unassigned equipment; checkout/return history; asset condition checklist; within-branch location; transfer request and clearance status.  
**Submodule visibility key:** `assets.asset_assignment` (proposed; validate in locally effective feature catalog before runtime use). **Existing Assets implementation:** none verified.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Custody workspace, current holder view, chronology & access guard | Intention: Track equipment custody and movement history within the authorized branch. Covers viewing available/assigned/pending-return assets, displaying current custodian details safely, browsing chronological assignment/location history, and enforcing branch/role access guards. | `assets.asset_assignment.open` | Assets & Maintenance / Asset Assignment | Assets; Employees; Reports & Analytics; Administration | Asset status and valid employee references → custody queue. | Proposed |
| Staff custody assignment, handover checklist & in-branch relocation | Intention: Issue equipment to eligible branch staff or relocate assets across counters/areas. Covers validating asset availability and current-branch employee eligibility, recording issue condition/accessories/acknowledgement, and logging within-branch room or counter relocations. | `assets.asset_assignment.assign_custodian` | Assets & Maintenance / Asset Assignment | Employees; Assets; Branches | Branch-eligible employee lookup + asset → one current custody assignment. | Proposed |
| Asset return acceptance, condition inspection & missing-asset case | Intention: Close or escalate equipment custody upon staff return or suspected loss. Covers recording returned equipment confirmation, inspecting return damage/faults (with Maintenance fault handoff), and escalating unreturned/lost items for manager investigation. | `assets.asset_assignment.return_asset` | Assets & Maintenance / Asset Assignment | Assets; Employees; Maintenance; Lifecycle | Open custody and return checklist → closed custody evidence. | Proposed |
| Employee offboarding clearance | Intention: Provide authoritative assigned/returned/damaged asset status to the Employees offboarding checklist. Covers: do not complete HR exit itself (Employee-linked asset custody status → `employees.documents_history.exit_clearance_status`). | `assets.asset_assignment.offboarding_asset_clearance` | Assets & Maintenance / Asset Assignment | Employees; Administration | Employee-linked asset custody status → `employees.documents_history.exit_clearance_status`. | Proposed |
| Authorized inter-branch asset transfer request & receipt handoff | Intention: Support future centrally approved equipment transfers without cross-branch operational browsing. Covers raising an outbound transfer request and confirming addressed receipt handover evidence locally. | `assets.asset_assignment.inter_branch_transfer_request` | Assets & Maintenance / Asset Assignment | Branches; Assets | Current branch asset + approved coordination request → local outbound request only. | Future |

### 5. Warranty & AMC

**Purpose:** Manage asset-specific warranty coverage, annual maintenance contracts (AMC), service eligibility and claim follow-up without duplicating Supplier records, Purchase evidence or payment processing.  
**Displayed items:** Coverage dates and terms; coverage provider; warranty/AMC status; contract evidence; included services; claim history; expiry and renewal reminders.  
**Submodule visibility key:** `assets.warranty_amc` (proposed; validate in locally effective feature catalog before runtime use). **Existing Assets implementation:** none verified.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Warranty workspace, terms registration, expiry status & provider link | Intention: Track manufacturer/vendor warranty coverage and provider contacts for branch assets. Covers listing coverage states (active, expiring, expired, no-coverage), capturing acquisition warranty terms/exclusions, and linking Supplier-owned or external service providers. | `assets.warranty_amc.open` | Assets & Maintenance / Warranty & AMC | Assets; Maintenance; Purchase; Suppliers; Overview; Reports & Alerts | Asset-linked coverage records → eligible local coverage list. | Proposed |
| Coverage eligibility check | Intention: Verify valid period, component/service type and available proof before suggesting covered repair. Covers: unknown is not free (Warranty terms and repair context → covered/partial/not-covered/unknown indicator). | `assets.warranty_amc.coverage_eligibility` | Assets & Maintenance / Warranty & AMC | Maintenance; Expenses | Warranty terms and repair context → covered/partial/not-covered/unknown indicator. | Proposed |
| Warranty claim creation, status tracking & evidence attachment | Intention: Manage asset warranty claims from fault submission through vendor resolution. Covers raising fault-linked warranty claims, tracking claim states (submitted, approved, rejected, repaired, closed), and linking protected invoice/photo/vendor evidence. | `assets.warranty_amc.create_warranty_claim` | Assets & Maintenance / Warranty & AMC | Maintenance; Suppliers; Assets | Existing repair fault + eligible coverage → local claim request. | Proposed |
| AMC contract registration, visit entitlement & renewal queue | Intention: Manage Annual Maintenance Contracts (AMC) and scheduled visit entitlements. Covers recording AMC scope/dates/provider, tracking remaining covered service visits against completed jobs, and surfacing upcoming contract renewal deadlines. | `assets.warranty_amc.amc_contract` | Assets & Maintenance / Warranty & AMC | Assets; Suppliers; Expenses; Maintenance; Overview; Reports & Alerts | Signed service agreement/approved terms → contract reference. | Proposed |
| AMC renewal approval & covered-charge cost-avoidance review | Intention: Control AMC contract renewals and flag avoidable repair bills covered by warranty/AMC. Covers recording renewal approval (delegating bill/payment to Expenses/Credit/Cash) and comparing repair charges against active coverage before expense recognition. | `assets.warranty_amc.amc_renewal_decision` | Assets & Maintenance / Warranty & AMC | Expenses; Credit & Dues; Cash Handling; Maintenance | Contract renewal decision → future owner financial source references. | Future |

### 6. Asset Lifecycle

**Purpose:** Own equipment condition evolution, cost-to-own analysis and controlled retirement/disposal events; keep accounting recognition, money movement and stock quantities with their respective domains.  
**Displayed items:** Current condition; age/useful life; lifetime repair spend; total cost of ownership; repair-versus-replace guidance; proposed depreciation; disposition history.  
**Submodule visibility key:** `assets.asset_lifecycle` (proposed; validate in locally effective feature catalog before runtime use). **Existing Assets implementation:** none verified.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Lifecycle workspace, condition history & useful-life tracking | Intention: Monitor equipment condition evolution and remaining service life. Covers viewing current lifecycle stage, recording versioned condition inspections with actor/reason, and comparing commissioning age against expected useful life. | `assets.asset_lifecycle.open` | Assets & Maintenance / Asset Lifecycle | Assets; Overview; Maintenance; Employees; Reports & Analytics | Asset master + maintenance/custody state → lifecycle view. | Proposed |
| Total cost of ownership (TCO), repair ratio & repair-vs-replace guidance | Intention: Evaluate equipment cost efficiency and advise on repair versus replacement. Covers calculating deduplicated acquisition plus maintenance-source costs, computing repair-to-acquisition cost ratios, and presenting age/downtime/recurrence trade-off guidance. | `assets.asset_lifecycle.total_ownership_cost` | Assets & Maintenance / Asset Lifecycle | Assets Overview; Reports & Analytics; Dashboard; Assets; Purchase; Administration | Purchase acquisition source + maintenance-source history + exclusions → non-ledger lifetime cost. | Proposed |
| Replacement request | Intention: Raise replacement recommendation and hand over acquisition to Purchase. Covers: do not create an invoice/order here (Approved lifecycle recommendation → Purchase-owner intake reference). | `assets.asset_lifecycle.replacement_request` | Assets & Maintenance / Asset Lifecycle | Purchase; Assets | Approved lifecycle recommendation → Purchase-owner intake reference. | Future |
| Depreciation policy display & provisional estimate | Intention: Provide non-statutory informational depreciation estimates once accounting rules are configured. Covers displaying the approved depreciation method/salvage rules and calculating clearly labeled provisional depreciation figures. | `assets.asset_lifecycle.depreciation_policy` | Assets & Maintenance / Asset Lifecycle | Reports & Analytics; Administration | Approved accounting method and eligibility → read-only explanation. | Future |
| Retirement review, scrap/disposal decision, loss resolution & replacement link | Intention: Govern end-of-life equipment retirement, write-off, and replacement traceability while preserving history. Covers submitting retirement requests, recording manager-approved scrap/disposal or irreparable loss outcomes, and linking retired tags to replacement assets. | `assets.asset_lifecycle.retirement_request` | Assets & Maintenance / Asset Lifecycle | Assets; Employees; Expenses; Reports & Analytics; Cash Handling; Asset Register; Purchase | Asset condition and custodian clearance → manager review. | Proposed |
| Asset sale handoff | Intention: Request a Sales-owned or separately approved disposal-sale transaction. Covers: Asset lifecycle tracks disposition only (Approved sale decision → future canonical sale/payments owner reference). | `assets.asset_lifecycle.asset_sale_handoff` | Assets & Maintenance / Asset Lifecycle | Sales & Billing; Cash Handling; Credit & Dues | Approved sale decision → future canonical sale/payments owner reference. | Future |

### 7. Reports & Alerts

**Purpose:** Provide immediate operational worklists, notifications and review actions; delegate longitudinal analytics, formal financial statements and exports to Reports & Analytics.  
**Displayed items:** Service due/overdue queue; expiring warranties and AMC; out-of-service warnings; repeat failure/cost exceptions; alert acknowledgement; report drill-down.  
**Submodule visibility key:** `assets.reports_alerts` (proposed; validate in locally effective feature catalog before runtime use). **Existing Assets implementation:** none verified.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Operational alerts workspace: service due, warranty expiry & AMC renewal queues | Intention: Consolidate actionable equipment maintenance and coverage deadlines for the active branch. Covers filtering priority alert queues for upcoming/overdue preventive service, expiring warranties, and AMC contract renewals with direct links to owner records. | `assets.reports_alerts.open` | Assets & Maintenance / Reports & Alerts | Assets; Dashboard; Maintenance; Warranty & AMC; Overview; Expenses | Local owner events and thresholds → actionable alert list. | Proposed |
| Out-of-service alert | Intention: Warn on verified equipment unavailability and surface the current fault/job owner link Covers: Maintenance downtime and lifecycle state → operational warning. | `assets.reports_alerts.out_of_service_alert` | Assets & Maintenance / Reports & Alerts | Orders & Tables; Dashboard | Maintenance downtime and lifecycle state → operational warning. | Proposed |
| Repeat-failure/cost-threshold warnings, escalation & local OS reminders | Intention: Escalate chronic equipment failures, high repair spend, and overdue work orders offline. Covers threshold-based repeat-fault and repair-cost warnings, overdue work escalation to local managers, and optional OS local notification reminders. | `assets.reports_alerts.local_notification_handoff` | Assets & Maintenance / Reports & Alerts | Maintenance; Lifecycle; Expenses; Employees; Assets; Administration | Local due queue + permission/system capability → optional device reminder. | Future |
| Alert acknowledgement, snooze controls, IST cutoff rules & audit trail | Intention: Manage alert review states and preserve an auditable notification trail. Covers acknowledging or snoozing alerts with reason (without falsely marking service complete), applying consistent IST business-date cutoffs, and logging alert resolution history. | `assets.reports_alerts.acknowledge_alert` | Assets & Maintenance / Reports & Alerts | Assets; Employees; Administration; All Assets submodules; Reports & Analytics | Read acknowledgement → alert state; source event unchanged. | Proposed |
| Detailed reports handoff | Intention: Open Reports & Analytics for historical repair spend, cost trend, downtime analysis and exports under Reports-owned permission Covers: Asset-local filters and allowed context → Reports-owned detailed view. | `assets.reports_alerts.reports_navigation` | Assets & Maintenance / Reports & Alerts | Reports & Analytics; Administration | Asset-local filters and allowed context → Reports-owned detailed view. | Future |

## C. Functional Behavior, Guardrails and Acceptance Criteria

**Local-first and branch isolation**

- Assets listing, service work, warranty checks, assignment, history and alerts can be used without a successful hosting request after authorized device activation and local data readiness. Reject writes if the local active branch, device assignment, role or required function authorization is not valid.
- Records and counts are strictly scoped to current authorized active `branch_id`; no all-branches selector, cross-branch comparison, foreign staff list or globally aggregated financial data appears in Assets or any Assets-linked tile.
- Repeated work-order submission, service completion, expense handoff and inventory consumption must not silently duplicate business effects. Data preserved locally must remain usable during network loss; sync failures must remain distinguishable from local save failures.

**Feature-key and permission enforcement**

- When `assets` is 0, no Assets navigation entry or direct action is usable. When `assets.maintenance` is 0, the maintenance tab, quick links, notification actions and direct service dispatch are inaccessible. When `assets.maintenance.report_fault` is 0, all fault-report entry points are hidden/disabled and a direct call is rejected even if the parent tab is visible.
- Evaluate the effective local module/submodule/function catalog together with logged-in role, local plan ceiling, active device and branch scope. Inform an authorized user of any restriction or upgrade requirement without leaking hidden sensitive values.
- If a function is consumed elsewhere, the consumer must gate the **owner's canonical key** and avoid inventing a duplicate consumer namespace. If the owner function is disabled, every consumer affordance must be disabled as well.

**Domain ownership and integrity**

- Asset identity changes retain history and must reject tag conflicts. Equipment used in the business is not automatically an Inventory saleable stock item. Initial acquisition details must remain linked to Purchase evidence where present.
- Maintenance owns physical fault/work-order/service evidence; supplier contact records remain Supplier-owned; technician employment data remains Employee-owned; consumable part movements remain Inventory-owned; approved operating expense recognition remains Expenses-owned; actual cash outflow remains Cash Handling-owned; supplier dues remain Credit-owned.
- Warranty and AMC checks distinguish eligible, not eligible and unknown. Completion does not imply payment, warranty settlement or confirmed return-to-service without explicit approved evidence.
- Asset custody acknowledgement and return remain Assets-owned and are merely read by Employee offboarding; do not auto-deduct missing assets from salary.
- Proposed total cost of ownership is a source-linked, non-accounting equipment decision indicator, not net profit, tax depreciation or an independent financial ledger. Detailed trend reporting and exports are delegated to Reports & Analytics.

**Operational user experience**

- Keep Overview first and preserve seven named submodules. Provide consistent empty, loading, error and permission-denied states; do not show fabricated zero counts when data is missing.
- Offer manual asset identifier entry even if a future camera or label printer is unavailable. Protect photos, serials, staff identities, supplier contacts and documents under appropriate local access controls.
- On Android mobile and Windows desktop, use existing common theme, navigation and screen patterns rather than adding a separate unrelated UI implementation.

**Acceptance gate:** All seven submodules and their intended visibility keys, canonical owner functions, branch isolation, direct-call authorization, no-duplicate source rules, no-network business operation, and cross-module handoff tests must be explicitly approved and verified before any Assets function is reclassified from Proposed/Future to Implemented.

## D. Cross-Module Dependency Matrix

**Interpretation:** The key is always the owning function's canonical key, even when a different module displays it. `Future Integration` denotes an unimplemented or unapproved workflow, not proof of a working link.

| Canonical Function Key | Function Owner | Consumers | Expected Interaction |
| --- | --- | --- | --- |
| `assets.overview.branch_asset_health` | Assets & Maintenance / Overview | Branches; Dashboard | Expose read-only current-branch equipment health; the documented Branches consumer reuses this key. |
| `assets.overview.maintenance_due_summary` | Assets & Maintenance / Overview | Dashboard | Present immediate count and deep link, without creating Dashboard-owned historical analytics. |
| `assets.asset_register.purchase_reference` | Assets & Maintenance / Asset Register | Purchase; Expenses | Link capital acquisition evidence; Purchase retains invoice/order authority and Expenses excludes capital purchases from ordinary operating expense. |
| `assets.asset_register.supplier_reference` | Assets & Maintenance / Asset Register | Suppliers; Maintenance | Reference Supplier-owned identity and provider details; avoid a second Supplier directory. |
| `assets.asset_register.qr_label` | Assets & Maintenance / Asset Register | Maintenance; Administration | Resolve a stable asset identity without exposing confidential or license values. |
| `assets.maintenance.report_fault` | Assets & Maintenance / Maintenance | Employees; Orders & Tables | Use equipment condition for branch operations and work-order handoff; do not change kitchen orders. |
| `assets.maintenance.assign_technician` | Assets & Maintenance / Maintenance | Employees; Suppliers | Lookup locally eligible employee/provider; roster and supplier masters stay with owners. |
| `assets.maintenance.parts_inventory_handoff` | Assets & Maintenance / Maintenance | Inventory; Purchase | Future Integration: request a single Inventory-owned consumption movement, preserving stock ledger idempotency. |
| `inventory.products.product_lookup` | Inventory & Stock / Products | Assets & Maintenance / Maintenance | Use one catalog lookup for genuine stocked repair parts; not a separate spare-part master. |
| `inventory.stock_ledger.idempotent_posting` | Inventory & Stock / Stock Ledger | Assets & Maintenance / Maintenance | Future Integration: reuse Inventory's canonical duplicate-post protection for consumed parts. |
| `assets.maintenance.maintenance_charge_source` | Assets & Maintenance / Maintenance | Expenses; Cash Handling; Reports & Analytics | Provide canonical service-source evidence; do not auto-recognize OPEX or post cash. |
| `assets.maintenance.expense_source_handoff` | Assets & Maintenance / Maintenance | Expenses / Expense Entry | Future Integration: hand over approved maintenance charges exactly once. |
| `expenses.expense_entry.source_cost_link` | Expenses / Expense Entry | Assets & Maintenance; Reports & Analytics | Future Integration: Expenses decides whether a finalized service-source charge is recognized operating cost. |
| `expenses.expense_entry.ownership_classification` | Expenses / Expense Entry | Assets & Maintenance; Purchase | Exclude asset capital acquisition and route genuine eligible maintenance to Expenses. |
| `expenses.budget_reports.operating_scope` | Expenses / Budget & Reports | Assets & Maintenance; Reports & Analytics | Do not represent a capital asset acquisition as regular operating cost. |
| `cash.payments.record_expense_cash_payment` | Cash Handling / Cash In & Out / Payments | Assets & Maintenance; Expenses | Only Cash Handling posts a confirmed cash payout linked to authorized Expense source. |
| `credit.supplier_dues.supplier_outstanding` | Credit & Dues / Supplier Dues | Assets & Maintenance; Suppliers; Purchase | Future Integration: payable display references Credit; service invoice is not automatically settled. |
| `assets.asset_assignment.assign_custodian` | Assets & Maintenance / Asset Assignment | Employees; Branches | Track physical equipment custody; Employees owns staff master and HR records. |
| `assets.asset_assignment.offboarding_asset_clearance` | Assets & Maintenance / Asset Assignment | Employees / Staff Documents & History | Supply asset-return fact for employee offboarding; no HR offboarding state duplication. |
| `employees.documents_history.offboarding_checklist` | Employees / Staff Documents & History | Assets & Maintenance / Asset Assignment | Employee owns overall exit checklist; Assets supplies only its custody clearance. |
| `employees.documents_history.exit_clearance_status` | Employees / Staff Documents & History | Assets & Maintenance / Asset Assignment | Show joined clearance progress without Assets finalizing HR departure. |
| `assets.asset_assignment.inter_branch_transfer_request` | Assets & Maintenance / Asset Assignment | Branches | Future Integration: outbound intent only; destination branch records never become readable in current POS. |
| `branches.overview.current_branch_identity` | Branches / Overview | All Assets & Maintenance submodules | Reuse the device-activated branch context; do not add a branch picker. |
| `assets.warranty_amc.coverage_eligibility` | Assets & Maintenance / Warranty & AMC | Maintenance; Expenses | Coverage conditions inform bill review; cannot independently approve expense/refund. |
| `assets.warranty_amc.amc_renewal_decision` | Assets & Maintenance / Warranty & AMC | Expenses; Credit & Dues; Cash Handling | Future Integration: renewal decision is separate from bill recognition/payable/payment. |
| `assets.asset_lifecycle.total_ownership_cost` | Assets & Maintenance / Asset Lifecycle | Assets Overview; Dashboard; Reports & Analytics | Canonical non-ledger lifetime cost calculation; viewers reuse source, no duplicate computation. |
| `assets.asset_lifecycle.replacement_request` | Assets & Maintenance / Asset Lifecycle | Purchase | Future Integration: Purchase owns subsequent procurement; Assets owns recommendation. |
| `assets.asset_lifecycle.asset_sale_handoff` | Assets & Maintenance / Asset Lifecycle | Sales & Billing; Cash Handling | Future Integration: Sales/payment owner decides transaction pathway; Assets records physical disposition only. |
| `assets.reports_alerts.out_of_service_alert` | Assets & Maintenance / Reports & Alerts | Orders & Tables; Dashboard | Read-only equipment availability notice; Orders owns kitchen/table state. |
| `assets.reports_alerts.reports_navigation` | Assets & Maintenance / Reports & Alerts | Reports & Analytics | Future Integration: longitudinal reporting, analytics and exports owned by Reports. |
| `admin.system_maintenance.feature_catalog_status` | Administration / System & Maintenance | All Assets & Maintenance submodules | Inspect effective local feature policy; Assets does not define its own permission registry. |
| `admin.data_management.v2_onboarding_mapping` | Administration / Data Management | Assets & Maintenance | Future Integration: unapproved onboarding v2 extension delegates asset identity to Assets rather than duplicating importer. |
| `assets.reports_alerts.local_notification_handoff` | Assets & Maintenance / Reports & Alerts | Administration; shared OS adapter | Future Integration: optional permissioned local reminder; background delivery not presumed operational. |

## E. Open Decisions / Conflicts

| ID | Topic | Decision, conflict or unresolved reference |
| --- | --- | --- |
| NV-01 | Assets module UI and services | **Needs Verification.** No Assets-specific Dart page/service was found in inspected candidate locations; the module currently renders the shared shell placeholder. Full directory listing or future implementation must verify new implementation files. |
| NV-02 | Canonical function catalog | **Needs Verification.** The 40 assets.* keys in this document are proposed contracts, not verified deployed `app_features` records; reconcile against centrally supplied feature keys and avoid changing configuration in this task. |
| NV-03 | Permission precedence | **Needs Verification.** Effective module, submodule, function, role, plan and device precedence; stale catalog and offline fail-closed behavior require testable implementation policy. |
| NV-04 | Capitalization boundary | **Needs Verification.** Criteria distinguishing capital asset, small tool, consumable, saleable Inventory item and normal Expenses item need business approval. |
| NV-05 | Acquisition source linkage | **Needs Verification.** Purchase-derived versus legacy/manual asset creation, amount provenance, tax, freight and ownership proof are not finalized. |
| NV-06 | Service cost accounting | **Needs Verification.** Maintenance source, capital improvements, warranty credits, expense timing and single-recognition reconciliation with Expenses remain unapproved. |
| NV-07 | Spare-part posting | **Needs Verification.** Inventory consumption ownership is clear; the exact approved stock issue flow and any special maintenance reason/category remain Future Integration. |
| NV-08 | External service parties | **Needs Verification.** When a technician is not a registered Supplier or Employee, identity and provider privacy/approval rules are unresolved. |
| NV-09 | QR and hardware support | **Needs Verification.** Printable tag contents, QR collision policy, label printing and scanning adapter support on Android/Windows require device-specific approval. |
| NV-10 | Service calendar | **Needs Verification.** Date conventions, operating hours, usage counters, recurrence, clock changes and notification scheduling semantics need confirmation. |
| NV-11 | Warranty/AMC obligations | **Needs Verification.** Evidence requirements, contract ownership, included services, claim timing, renewal/partial coverage and provider acknowledgement require confirmation. |
| NV-12 | Depreciation and disposal policy | **Needs Verification.** Accounting method, salvage, asset sale recognition, taxation and manager approval are not approved; estimates remain Future. |
| NV-13 | Cross-branch physical transfer | **Needs Verification.** Requester/approver/receiving branch protocol is not defined. This POS cannot reveal or import another branch's operational records. |
| NV-14 | Asset clearance | **Needs Verification.** Staff offboarding/assignment acknowledgement, missing-item penalties and user visibility must be finalized without duplicating Employee payroll. |
| NV-15 | Reports and Dashboard owner references | **Needs Verification.** `lib/features/reports/Functional Expectation.md` and `lib/features/dashboard/Functional Expectation.md` were absent on inspected branch; do not invent their feature keys or detailed behaviors. |
| NV-16 | Other-module history completeness | **Needs Verification.** Full transcripts for the other module conversations and their explicit approvals were not independently accessible; repository documents provide partial verification. |
| NV-17 | Service downtime and safety | **Needs Verification.** Which equipment is operationally critical, who confirms restoration, and alert thresholds/escalation must be approved. |
| NV-18 | Data retention and audit | **Needs Verification.** Document/photo privacy, warranty attachments, immutable service history, purge rules and offline/sync conflict resolution need approval. |
| NV-19 | Role and plan limits | **Needs Verification.** Which plans include Assets, maximum asset counts and which of the four fixed staff roles can create/approve/repair/retire are not verified. |
| NV-20 | Inter-domain financial corrections | **Needs Verification.** Refunds, supplier credits, cancelled service, reversed payment and asset disposal adjustments must be explicitly owned before automation. |

### Status and approval decisions

- **Implemented:** Shared application navigation, activated module metadata access and generic module placeholder are visible in inspected source; they are not Assets business implementation. Assets module-specific Implemented function count is **0**.
- **Proposed:** All business features explicitly marked Proposed in the tables are design expectations derived from the current Assets & Maintenance discussion and reviewed ownership boundaries, **not** an instruction to create screens, services, tables or data.
- **Future:** Hardware scanning, automated jobs/notifications, accounting depreciation, inter-branch asset transfers, disposal sale, source-cost recognition, exact spare-part posting, and Reports integrations remain Future Integration until separately approved and coded.
- **Conflict handling:** Reusing `assets.overview.branch_asset_health` from Branches avoids a second branch equipment-health key. Total ownership cost is owned once by `assets.asset_lifecycle.total_ownership_cost`; Overview only previews it. Warranty renewal does not own Expenses/Credit/Cash settlement. Inventory remains the sole owner of stock movement.

## F. Source References

### Verified repository sources (branch `v1.0.1`, inspected 21 November 2026)

- [`.ai/AGENT_RULES.md`](../../../.ai/AGENT_RULES.md) — strict repository-only scope, 15 direct module folders, reuse-first and approval rules.
- [`.ai/PROJECT_CONTEXT.md`](../../../.ai/PROJECT_CONTEXT.md) — historical project architecture, incremental decisions; older initial snapshot descriptions must not override current code.
- [`lib/core/database/Data Inject/Modules/Assets & Maintenance.json`](../../core/database/Data%20Inject/Modules/Assets%20%26%20Maintenance.json) — verified module ID `assets` and bundled menu metadata.
- [`lib/features/assets/.gitkeep`](./.gitkeep) — reserved module folder; no Assets-specific implementation in the checked candidate page/service locations.
- [`lib/app.dart`](../../app.dart) — shared navigation; Assets currently resolves to generic module placeholder.
- [`lib/core/common/app_data_provider.dart`](../../core/common/app_data_provider.dart) — module/feature read provider.
- [`lib/core/database/app_database.dart`](../../core/database/app_database.dart) — active branch, module/feature sync storage and existing authorized local DB access; no schema changes are requested.

### Related functional expectation documents read on the same branch

| Owner module | Verified document |
| --- | --- |
| administration | [`lib/features/administration/Functional Expectation.md`](../administration/Functional%20Expectation.md) |
| branches | [`lib/features/branches/Functional Expectation.md`](../branches/Functional%20Expectation.md) |
| cash | [`lib/features/cash/Functional Expectation.md`](../cash/Functional%20Expectation.md) |
| credit_dues | [`lib/features/credit_dues/Functional Expectation.md`](../credit_dues/Functional%20Expectation.md) |
| customers | [`lib/features/customers/Functional Expectation.md`](../customers/Functional%20Expectation.md) |
| employees | [`lib/features/employees/Functional Expectation.md`](../employees/Functional%20Expectation.md) |
| expenses | [`lib/features/expenses/Functional Expectation.md`](../expenses/Functional%20Expectation.md) |
| inventory | [`lib/features/inventory/Functional Expectation.md`](../inventory/Functional%20Expectation.md) |
| orders | [`lib/features/orders/Functional Expectation.md`](../orders/Functional%20Expectation.md) |
| purchase | [`lib/features/purchase/Functional Expectation.md`](../purchase/Functional%20Expectation.md) |
| returns | [`lib/features/returns/Functional Expectation.md`](../returns/Functional%20Expectation.md) |
| sales | [`lib/features/sales/Functional Expectation.md`](../sales/Functional%20Expectation.md) |
| suppliers | [`lib/features/suppliers/Functional Expectation.md`](../suppliers/Functional%20Expectation.md) |

**Unavailable peer owner documents:** `lib/features/dashboard/Functional Expectation.md` and `lib/features/reports/Functional Expectation.md` were not found on the inspected branch (**Needs Verification**). The current source code for Dashboard was inspected separately; this does not establish a completed Reports owner specification.

**Discussion references:** This conversation's *Assets & Maintenance Module Development* scope proposed the seven submodules, QR tag, preventive servicing, maintenance cost tracking and total cost of ownership. Relevant November 2026 project conversations addressed Inventory, Suppliers, Purchase, Sales & Billing, Orders & Tables, Cash Handling, Expenses, Returns & Refunds, Employees, Branches, Administration, Customers, Credit & Dues, Dashboard and Reports & Analytics. Full direct conversation URLs and exhaustive transcripts were not all available; these are contextual references only and need verification before claiming implementation approval.

**Documentation-only change boundary:** This file is the sole authorized change for this task. It makes no claim to have updated or implemented local feature flags, data models, service code, database, hosting, API, app navigation or tests.
