# KALLAH POS — Branches Module: Functional Expectations

**Document type:** Functional requirements and ownership contract, not authorization to implement code, APIs, feature configuration, or database schemas.  
**Repository:** `mani-baskar/App_Kallah_POS`  
**Branch:** `v1.0.1`  
**File:** `lib/features/branches/Functional Expectation.md`  
**Research date:** November 21, 2026  
**Coverage:** 7 submodules, 39 active read-only function rows, 31 cross-module dependency rows, and 12 tracked verification items (obsolete Branches mutation proposals excluded).

## A. Module Overview

**Module:** Branches (Branch Management).  
**Module visibility key:** `branches` — verified against the existing module JSON identity; after activation, local SQLite `app_modules` is authoritative for module display.  
**Purpose:** Provide read-only information about the **single active branch authorized for this device**: identity, assigned devices/staff, effective settings, permitted performance summaries and transfer status. Branches does not create, edit, approve, revoke, assign, dispatch, receive or save any business/security changes.  
**Scope:** Permission-gated current-branch views and deep links to the actual owner modules. Do not duplicate sales processing, inventory stock movements, payroll, licenses, credits, analytics, or dues logic owned elsewhere.  
**Submodule count:** **7**.  
**Submodules:** Overview; Branch Management; Device Management; Staff Allocation; Branch Configuration; Stock Transfer; Branch Performance.

### Verified Existing Implementation vs. Planned Work

| Status | Verified observation / functional expectation |
|---|---|
| Implemented | The `lib/features/branches/` folder already exists. Before this document was created it contained only `.gitkeep`; there is no Branches-specific page, service, or functioning set of seven tabs. |
| Implemented | `lib/core/database/Data Inject/Modules/Branches.json` defines the stable preview ID `branches`, its label, icon, display order and seed status. Activated navigation reads module configuration from local SQLite `app_modules`. |
| Implemented | `lib/app.dart` loads the module registry. Branches currently reaches a generic placeholder rather than a dedicated `BranchesPage`. |
| Implemented | `AppDatabase` stores active tenant/branch context and exposes branch-scoped roster and feature reads; `AppDataProvider` exposes `branch.roster`, `branch.devices`, `branch.users`, and `features`. These are shared foundations, **not** Branches feature implementations. |
| Implemented | `SystemSync` can apply centrally managed module, feature, plan, and active-branch roster snapshots to local SQLite. Its system interval is currently one hour. No independent branch-management write workflow is established by this capability. |
| Implemented | Shared `UiSubModuleNavigation` supports Overview-first ordering, tracking selected swipe tabs, scrolling the active tab into view, and hiding tab navigation after five idle seconds. Branches has not yet integrated this UI component. |
| Proposed | The current-branch views, guarded controls, preference screens, and module navigation described in the tables below. |
| Future | Centrally approved create/deactivate/reassign requests, robust cross-branch transfer handoff, Credit integration, and a separate authorized multi-branch administration application. |

**Binding scope decision:** An earlier discussion considered totals across branches, cross-branch sales/profit comparisons, rankings, and an all-branches filter. Those suggestions **conflict with the later approved strict single-branch POS boundary** and therefore must **not** be implemented in this app. Any organization-wide analytics or branch comparison belongs to a future, separate authorized application.

### Shared Functional, Visibility, and Security Requirements

1. **Strict offline-first:** Every business read/write must use **local SQLCipher SQLite** within the activated, authorized `branch_id` and tenant context. Never accept a different branch identifier from navigation parameters, user input, QR content, or deep links as authority.
2. **Server boundary:** Hosting is only for backups, approved synchronization/relay, and centrally owned configuration distribution. No POS business action should depend on live hosting-side business queries or the operational records of another branch.
3. **Module visibility:** Local `app_modules` controls `branches` and separately controls the registered Administration module ID `administration`. If Administration is disabled (`0`), all information, buttons, cards, links and features sourced from Administration must disappear inside Branches. The same applies when the individual owning function is disabled or read access is denied. Runtime enforcement has not yet been implemented by this document.
4. **Submodule/function visibility:** Example view keys `branches.staff_allocation` and `branches.staff_allocation.current_roster`. If the corresponding visibility/entitlement value is `0`, hide or disable **all** related screens, buttons, menu items, cards, charts, actions, shortcuts, and deep-link entry points. Value `1` does not bypass role/plan/access validation.
5. **Direct invocation security:** Validate authorized tenant, branch, user session, role, plan, module, submodule, and function on every action, even when invoked directly. Show an appropriate access-denied or plan-upgrade notice without returning protected data. Deny safely when required cached policy is invalid or missing.
6. **Canonical ownership:** A single business function has only **one canonical feature key**, even when displayed in multiple modules. Consumers reuse the owner's key and service rather than adding a duplicate consumer-owned toggle. External-module keys in this document are provisional until checked against their finalized owners (**Needs Verification**).
7. **Key convention:** Reuse a single canonical `<owner_module>.<owner_submodule>.<function>` key, in lowercase snake_case. The Branches module key is `branches`. Administration's registered module ID remains `administration`, but the approved function-key prefix in Administration's own document is **`admin.*`**. No competing aliases may be registered; the actual hosted/SQLite feature catalog still needs verification.
8. **Business ownership boundaries:** Employees owns staff profiles/payroll; Inventory owns stock movements; Sales/Cash owns payments; Purchase owns procurement; Credit owns dues; Reports owns analytics. Administration alone owns licensing, devices, access, security and governed settings. **Owner-only Administration entry/edit access** does not extend to Manager; a Manager may see only separately permitted read-only projections inside Branches.
9. **Independent limits:** Plan device limits and plan staff limits are separate. Read approved per-plan limits from verified local policy; do not hardcode an assumed number for Mini, Silver, Gold, or Diamond.
10. **No foreign operational data:** Never import, synchronize, or display another branch's sales, profits, stock, staff, customers, cash, expenses, or reports. Future inter-branch transfers may use only a separately authorized **minimal destination identity** and **transfer-specific addressed messages**; this requires explicit approval.
11. **Shared tab UX:** Reuse the existing navigation template. Overview stays first and is not reorderable. Any other reordering requires separate approval; active swipe tabs must remain visible, idle navigation can auto-hide after five seconds, and navigation should return on user activity without truncating labels unnecessarily.
12. **Local read boundary:** Branches uses the activated branch's trusted local SQLite snapshot only and performs no mutations. Approved actions in owning modules remain local-first and must implement their own protected write/sync contracts.

### Approved Cross-Module Read-Only and Permission Contract

1. All **seven Branches submodules remain**, but only show information and allowed View links. A Branches view must never perform editing, activation, device revocation/reassignment, role changes, staff transfers, configuration saves, stock transfer execution or other mutation.
2. **Administration is an Owner-only action area.** For Managers and other roles, show only a separately authorized, non-sensitive read-only Branches projection. No Admin edit route or action may be accessible merely because the Branches view is visible.
3. **Edit navigation:** Show an Edit/Manage button only for an authenticated Owner whose Administration module, target submodule, owning function, plan and role/edit permission all allow it. Tap opens the corresponding Administration submodule and page; nothing is edited in Branches. Without that permission, omit the Edit button entirely; show View only when its read entitlement exists.
4. **Visibility propagation:** If the Administration module itself is disabled, every Administration-owned card, field, feature, action, view and deep link in Branches must be hidden. The same applies to a disabled or unverified owning function, invalid permission snapshot or denied read permission. Reused non-Admin functions also respect their own module/feature gates. Never leak protected data through a generic dashboard, cached card or direct route.
5. **Canonical key reuse:** The approved existing Admin references are `admin.license_devices.device_list`, `admin.license_devices.device_user_mapping`, `admin.license_devices.device_quota`, `admin.license_devices.device_reassignment_request` (read-only request status or permission-checked Owner handoff only), and `admin.business_settings.tax_defaults`. Branch Device Summary reads device quota plus device list; device status reuses device list; audit view may reuse `admin.access_security.audit_log_view` only when filtered device events are actually available and authorized.
6. **No false equivalence:** `admin.license_devices.activation_health` is read-only activation status, not an activation command. `admin.license_devices.plan_summary` does not itself implement staff limit validation; no cap may be shown without a verified independent policy. `admin.access_security.role_permission_matrix` is a read-only role summary, not an access-grant or new permission-check engine. Actual device revocation is an Owner/Administration matter and is not a Branches action.
7. All business data stays restricted to the device's authorized active `branch_id` in local SQLCipher SQLite; do not display another branch's devices, staff, sales, stock, financials or operational records. Sensitive values require the owning function's separate read entitlement.
8. This is a **documentation contract**, not confirmation that Flutter routing, permission gates, or these future views already work. No new Dart/API/SQL implementation is authorized.

## B. Submodule Functional Tables

### 1. Overview

**Purpose:** Provide the authorized active branch's identity, readiness indicators, policy-safe summaries, and entry points without exposing any other branch.

**Display items:** Branch name and code, status, contact details, opening-hours summary, device/staff indicators, synchronization notice, and permission-aware shortcuts.

**Submodule visibility key:** `branches.overview`. If disabled (`0`), hide the tab, its contents, actions, and entry points. Even when enabled (`1`), every underlying function still requires its own authorization.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Active branch identity, isolation notice & operational status | Intention: Establish and display the single activated branch boundary for the device. Covers showing the activation-bound branch name/code (with no multi-branch switcher), explaining strict single-branch data isolation, and displaying active/inactive branch status. | `branches.overview.current_branch_identity` | Branches / Overview | Dashboard; Administration; Branches; All business modules; Activation | Activation session → authorized local branch identity → read-only UI | Proposed |
| Branch contact summary, today's schedule & permission-aware quick links | Intention: Present read-only active-branch contact/schedule summary and gated submodule navigation. Covers displaying current-branch address, phone, business type, today's planned local operating hours, and role/feature-filtered quick links to the other six Branches tabs. | `branches.overview.contact_summary` | Branches / Overview | Customers; Suppliers; Orders; Sales; Other six Branches submodules | Current-branch profile → read-only contact summary | Proposed |
| Branch Device Summary | Intention: Show current-branch device count/status by composing the existing Admin roster and quota. Covers: View only (Administration roster + quota → authorized local active-branch summary; hidden when owner module/key is disabled). | `admin.license_devices.device_quota` + `admin.license_devices.device_list` | Administration / License & Devices | Branches / Overview, Device Management | Administration roster + quota → authorized local active-branch summary; hidden when owner module/key is disabled | Proposed (read-only) |
| Current Branch Staff Count | Intention: Show only an authorized count of staff assigned to this branch. Covers: no payroll or other-branch roster (Authorized staff roster → local SQLite → aggregate count). | `employees.overview.branch_staff_count` | Employees / Overview | Branches / Overview, Staff Allocation | Authorized staff roster → local SQLite → aggregate count | Proposed |

### 2. Branch Management

**Purpose:** View verified current-branch profile and lifecycle status only. Branch creation, profile editing and deactivation are not offered here.

**Display items:** Branch code, name, business type, address, contact, logo, activation status, and requested-change status.

**Submodule visibility key:** `branches.branch_management`. If disabled (`0`), hide the tab, its contents, actions, and entry points. Even when enabled (`1`), every underlying function still requires its own authorization.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Current branch profile, contact/address, branding preview & lifecycle status | Intention: Provide a comprehensive read-only profile of the activated branch without local mutation controls. Covers viewing full permitted branch identity, category, address/phone, local logo/branding preview, and active/deactivated lifecycle restrictions. | `branches.branch_management.profile_view` | Branches / Branch Management | Administration; Dashboard; Customers; Suppliers; Invoicing; Orders; Inventory; Sales; Activation | Local, authorized branch metadata → branch profile | Proposed |
| Read-Only Branch Code | Intention: Display the activation-bound branch code without supporting arbitrary creation or modification Covers: Activation binding → local branch code → read-only field. | `branches.branch_management.branch_code_readonly` | Branches / Branch Management | Sales, Data Import, Administration | Activation binding → local branch code → read-only field | Proposed |

### 3. Device Management

**Purpose:** Provide the current branch's device-assignment view while retaining activation, license limits, revocation, and device security ownership in Administration.

**Display items:** Device label, platform, active/disabled state, assigned user/role, plan policy status, and access guidance.

**Submodule visibility key:** `branches.device_management`. If disabled (`0`), hide the tab, its contents, actions, and entry points. Even when enabled (`1`), every underlying function still requires its own authorization.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Assigned branch devices, platform/active status & read-only revocation state | Intention: Display the active branch's assigned Android/Windows device roster, platform/status, and user-role bindings read-only. Covers listing branch devices from SystemSync branch.devices, showing active/disabled revocation status, and viewing assigned user/role labels without local mutation controls. | `admin.license_devices.device_list` | Administration / License & Devices | Branches / Device Management | SystemSync branch.devices → local SQLite device roster → shared list | Proposed (read-only) |
| Assigned Device User | Intention: Display only permitted device/user/role labels for the active branch. Covers: no changes (Branch-scoped roster → assigned user label and role). | `admin.license_devices.device_user_mapping` | Administration / License & Devices | Branches / Device Management, Employees | Branch-scoped roster → assigned user label and role | Proposed (read-only) |
| Plan Device Limit | Intention: Display current-branch device quota and permitted usage from the verified policy. Covers: staff cap is independent (Locally synchronized plan snapshot → policy-safe limit summary). | `admin.license_devices.device_quota` | Administration / License & Devices | Branches / Device Management | Locally synchronized plan snapshot → policy-safe limit summary | Proposed (read-only) |
| Activation Health (View Only) | Intention: Display the current device's activation status only. Activation/rebinding remains in the separate existing Activation owner workflow Covers: Existing trusted Activation session → local health summary, no activation command or credentials. | `admin.license_devices.activation_health` | Administration / License & Devices | Branches / Device Management | Existing trusted Activation session → local health summary, no activation command or credentials | Proposed (read-only) |
| Reassignment Status / Owner Handoff | Intention: View an existing reassignment request's status only, where available. Covers: authorized Owner may navigate to the Admin-owned page for editing. No local action (Admin request state → current-branch status; optional protected Owner-only Administration navigation). | `admin.license_devices.device_reassignment_request` | Administration / License & Devices | Branches / Device Management | Admin request state → current-branch status; optional protected Owner-only Administration navigation | Future (conditional view) |
| Device Assignment Audit (View Only) | Intention: Show only permission-approved current-branch device-related audit events already recorded in Administration. Covers: hide this view if no verified device-event coverage exists (Admin audit log → authorized current-branch device-event filter → View only). | `admin.access_security.audit_log_view` | Administration / Access & Security | Branches / Device Management | Admin audit log → authorized current-branch device-event filter → View only | Future (conditional view) |

### 4. Staff Allocation

**Purpose:** Display authorized current-branch staff allocation and status only; staff transfers, assignment changes and role approval are executed only in their separately approved owning workflows.

**Display items:** Current branch roster, assigned role, active status, effective dates, temporary/permanent allocation type, approval state, and allowed staff count.

**Submodule visibility key:** `branches.staff_allocation`. If disabled (`0`), hide the tab, its contents, actions, and entry points. Even when enabled (`1`), every underlying function still requires its own authorization.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Current branch staff roster & allocation status | Intention: Display the active branch's synchronized staff roster and assignment states read-only. Covers listing users allocated to this branch from SystemSync branch.users and showing each member's active/inactive allocation status without cross-branch roster access. | `branches.staff_allocation.current_roster` | Branches / Staff Allocation | Employees; Administration | SystemSync branch.users → local SQLite → assignment list | Proposed |
| Employee Profile Link | Intention: Open the Employee module's canonical authorized profile. Covers: do not duplicate payroll, attendance, or employee master changes (Current-branch employee reference → Employees-owned profile view). | `employees.staff_directory.employee_profile_view` | Employees / Staff Directory | Branches / Staff Allocation | Current-branch employee reference → Employees-owned profile view | Proposed |
| Staff Count / Cap Summary (View Only) | Intention: Display current branch staff count. Covers: display a staff cap only if an independent verified local plan policy explicitly provides it, never from device quota (Trusted plan snapshot + Employees count → read-only summary; hide unverified cap and all Admin-derived data when Admin disabled). | `admin.license_devices.plan_summary` + `employees.overview.branch_staff_count` | Administration / License & Devices | Branches / Staff Allocation, Employees | Trusted plan snapshot + Employees count → read-only summary; hide unverified cap and all Admin-derived data when Admin disabled | Future (conditional view) |
| Effective Role / Access Summary (View Only) | Intention: Show only permitted current-branch role/rights summary. Covers: no role change, grant, revoke or new branch security check (Administration-owned current-branch effective roles → permission filtered read-only summary; owner service performs enforcement). | `admin.access_security.role_permission_matrix` | Administration / Access & Security | Branches / Staff Allocation | Administration-owned current-branch effective roles → permission filtered read-only summary; owner service performs enforcement | Future (conditional view) |
| Temporary Staff Transfer Request Status (View Only) | Intention: Surface the status of any centrally approved exceptional temporary staff transfer involving the active branch without exposing foreign branch rosters or mutating assignments locally. | `branches.staff_allocation.temporary_transfer_request` | Branches / Staff Allocation | Branches / Staff Allocation; Employees / Staff Directory; Administration | Centrally authorized transfer request state → read-only active-branch status view | Future (conditional view) |

### 5. Branch Configuration

**Purpose:** Display effective approved current-branch preferences only; no settings editor, validation or save exists in Branches.

**Display items:** Opening hours, receipt identity, invoice prefix, tax-policy summary, printer binding, supported payment modes, footer, locale, and order modes.

**Submodule visibility key:** `branches.branch_configuration`. If disabled (`0`), hide the tab, its contents, actions, and entry points. Even when enabled (`1`), every underlying function still requires its own authorization.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Operating Hours Configuration | Intention: Display approved opening hours and holidays only. Covers: never edit the schedule here (Verified current-branch schedule → read-only display). | `branches.branch_configuration.opening_hours` | Branches / Branch Configuration | Orders, Dashboard | Verified current-branch schedule → read-only display | Proposed (read-only) |
| Receipt branding, footer text & locale/time defaults (View Only) | Intention: Display effective read-only receipt presentation and locale preferences for the active branch. Covers viewing approved receipt header/branding, footer text, and IST date/time/locale defaults without local editing. | `branches.branch_configuration.receipt_branding` | Branches / Branch Configuration | Sales & Billing; Orders; Employees; Sales | Approved branding snapshot → read-only display | Proposed (read-only) |
| Invoice Prefix Policy | Intention: Display effective prefix only. Covers: Sales remains invoice sequence owner (Existing owner prefix policy → read-only display; Sales generates numbering). | `branches.branch_configuration.invoice_prefix` | Branches / Branch Configuration | Sales & Billing | Existing owner prefix policy → read-only display; Sales generates numbering | Proposed (read-only) |
| Tax Default Summary | Intention: Display approved current-branch tax settings only. Covers: no duplicate tax engine or Branches editor (Admin owner policy → verified local current-branch tax default → permission-gated read-only view). | `admin.business_settings.tax_defaults` | Administration / Business Settings | Branches / Branch Configuration, Sales | Admin owner policy → verified local current-branch tax default → permission-gated read-only view | Proposed (read-only) |
| Receipt Printer Binding | Intention: Display existing printer assignment only. Covers: no select, test or edit action (Existing printer profile → read-only display). | `branches.branch_configuration.printer_binding` | Branches / Branch Configuration | Sales, Orders | Existing printer profile → read-only display | Proposed (read-only) |
| Permitted Payment Methods | Intention: Display configured allowed tenders. Covers: no tender policy editing or payment execution (Approved tender policy → read-only display). | `branches.branch_configuration.allowed_payment_methods` | Branches / Branch Configuration | Sales, Cash Handling | Approved tender policy → read-only display | Proposed (read-only) |
| Order Service Modes | Intention: Display enabled service modes without changing Orders behavior Covers: Existing authorized service modes → read-only display. | `branches.branch_configuration.service_mode` | Branches / Branch Configuration | Orders & Tables | Existing authorized service modes → read-only display | Proposed (read-only) |

### 6. Stock Transfer

**Purpose:** Display permitted read-only transfer status only. Transfer lifecycle transactions, approvals, receipt and stock postings are owned outside Branches and need separate approval.

**Display items:** Minimal authorized destination identity, existing transfer lines, status timeline, addressed notices and current-branch availability preview; no mutation controls.

**Submodule visibility key:** `branches.stock_transfer`. If disabled (`0`), hide the tab, its contents, actions, and entry points. Even when enabled (`1`), every underlying function still requires its own authorization.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Stock transfer lines, minimal destination label & status timeline (View Only) | Intention: Track authorized inter-branch stock transfer progress for the active branch without exposing foreign branch operations. Covers displaying minimal counterparty branch identity, transfer item quantities, and chronological transfer status timeline. | `branches.stock_transfer.status_timeline` | Branches / Stock Transfer | Future Integration: Central Branch Directory; Inventory | Current-branch transfer events → timeline | Future (read-only) |
| Available Stock Preview (View Only) | Intention: Read local current-branch Inventory availability without reserving or moving stock Covers: Source-branch local SQLite stock → availability validation. | `inventory.stock_balance.available_to_transfer` | Inventory / Stock Balance | Branches / Stock Transfer | Source-branch local SQLite stock → availability validation | Future (read-only) |
| Addressed Transfer Notices (View Only) | Intention: Display permitted notices addressed to this current branch. Covers: no accept or receive action (Existing addressed transfer notice → read-only local inbox). | `branches.stock_transfer.inbound_inbox` | Branches / Stock Transfer | Future Integration: Receiving Branch POS | Existing addressed transfer notice → read-only local inbox | Future (read-only) |
| Transfer Receipt Discrepancy (View Only) | Intention: Show authorized current-branch transfer receipt differences such as shortage, excess or damage without accepting, reconciling, posting or editing a transfer Covers: Permitted addressed transfer receipt and local inspection evidence -> permission-gated discrepancy summary for this branch only; resolution and stock movements remain with separately approved owners. | `branches.stock_transfer.receipt_discrepancy` | Branches / Stock Transfer | Branches; Dashboard; Reports; Returns & Refunds; Inventory | Permitted addressed transfer receipt and local inspection evidence -> permission-gated discrepancy summary for this branch only; resolution and stock movements remain with separately approved owners. | Future (read-only) |
| Transfer Dispatch Confirmation Contract | Intention: Represent the authorized outbound stock-transfer dispatch confirmation for the source branch so Inventory Stock Ledger can record the outward movement (`inventory.stock_ledger.record_transfer_out`) exactly once. | `branches.stock_transfer.confirm_dispatch` | Branches / Stock Transfer | Branches / Stock Transfer; Inventory / Stock Ledger | Authorized outbound transfer approval → Inventory outward stock movement handoff | Future |
| Transfer Receipt Confirmation Contract | Intention: Represent the authorized inbound stock-transfer receipt confirmation for the receiving branch so Inventory Stock Ledger can record the inward movement (`inventory.stock_ledger.record_transfer_in`) exactly once. | `branches.stock_transfer.confirm_receipt` | Branches / Stock Transfer | Branches / Stock Transfer; Inventory / Stock Ledger | Authorized addressed transfer receipt acceptance → Inventory inward stock movement handoff | Future |

### 7. Branch Performance

**Purpose:** Provide current-branch readiness and consumer summaries only; never introduce all-branch filters, branch rankings, or profit/sales comparisons.

**Display items:** Operational readiness, permitted current-branch KPIs, active orders, low-stock alerts, staff readiness, cash-session status, and gated reports.

**Submodule visibility key:** `branches.branch_performance`. If disabled (`0`), hide the tab, its contents, actions, and entry points. Even when enabled (`1`), every underlying function still requires its own authorization.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Branch Operational Readiness | Intention: Show safe, local operational-readiness indicators for the active branch only Covers: Current-branch status and authorized readiness signals → UI. | `branches.branch_performance.operational_readiness` | Branches / Branch Performance | Dashboard, Administration | Current-branch status and authorized readiness signals → UI | Proposed |
| Current Branch Sales KPI | Intention: Reuse Dashboard's current-branch KPI computation instead of calculating another sales aggregate Covers: Dashboard owner → authorized local branch sales KPI. | `dashboard.overview.branch_sales_kpi` | Dashboard / Overview | Branches / Branch Performance | Dashboard owner → authorized local branch sales KPI | Proposed |
| Active Orders Count | Intention: Reuse Orders' count of open orders belonging exclusively to this branch Covers: Orders local branch aggregate → summary. | `orders.overview.active_orders_count` | Orders & Tables / Overview | Branches / Branch Performance | Orders local branch aggregate → summary | Proposed |
| Low Stock Alert Summary | Intention: Reuse Inventory's low-stock count and alert state for the active branch only Covers: Inventory local branch alerts → summary indicator. | `inventory.reorder_alerts.low_stock_summary` | Inventory / Reorder Alerts | Branches / Branch Performance | Inventory local branch alerts → summary indicator | Proposed |
| Staff Availability Snapshot | Intention: Show an authorized staff-availability summary. Covers: attendance and payroll remain owned by Employees (Employees current-branch availability summary → readiness). | `employees.overview.staffing_availability` | Employees / Overview | Branches / Branch Performance | Employees current-branch availability summary → readiness | Proposed |
| Current Cash Shift Status | Intention: Display local cash-session status without owning settlement or daily cash closing Covers: Current branch cash-session summary → read-only status. | `cash.overview.current_shift_status` | Cash Handling / Overview | Branches / Branch Performance | Current branch cash-session summary → read-only status | Proposed |
| Current Branch Expense Link | Intention: Navigate to the owner module's expense detail/summary rather than duplicating financial calculations Covers: Expenses-owned local branch summary → permission-gated link. | `expenses.overview.branch_expense_summary` | Expenses / Overview | Branches / Branch Performance | Expenses-owned local branch summary → permission-gated link | Future |
| Detailed Reports Link | Intention: Open branch-scoped historical reports and exports through Reports & Analytics. Covers: never expose branch ranking (Reports-owned current-branch view → gated navigation). | `reports.overview.branch_reports_navigation` | Reports & Analytics / Overview | Branches / Branch Performance | Reports-owned current-branch view → gated navigation | Future |
| Sensitive KPI Privacy Guard | Intention: Apply the same masking/unlock policy as Dashboard before displaying sensitive financial values Covers: Shared privacy state + feature authorization → masked or revealed KPI. | `dashboard.overview.financial_privacy_guard` | Dashboard / Overview | Branches / Branch Performance | Shared privacy state + feature authorization → masked or revealed KPI | Future |

## C. Cross-Module Dependency Matrix

**Interpretation:** The matrix lists permission-filtered owner-feature reuse for read-only Branches, never authorization to implement new owner workflows. Admin-derived data must be hidden when the Administration module or its feature is disabled; non-Admin future owner keys may need catalog verification.

| Canonical Function Key | Function Owner | Consumers | Expected Interaction |
|---|---|---|---|
| `branches.overview.current_branch_identity` | Branches / Overview | Dashboard, Administration | Use the active device-bound branch only; no branch switcher. |
| `branches.branch_management.profile_view` | Branches / Branch Management | Administration, Sales, Customers, Suppliers | Consume only this branch's verified identity metadata. |
| `admin.license_devices.device_list` | Administration / License & Devices | Branches / Overview, Device Management | View only current-branch device roster and status; hidden if Administration or device-list feature is disabled. |
| `admin.license_devices.device_quota` | Administration / License & Devices | Branches / Overview, Device Management | Display permitted local device quota; combine with device list for Branch Device Summary; do not equate with staff cap. |
| `admin.license_devices.device_user_mapping` | Administration / License & Devices | Branches / Device Management | View permission-filtered current-branch device/user bindings; never edit assignments. |
| `admin.license_devices.activation_health` | Administration / License & Devices | Branches / Device Management | View activation health only; no device activation command. |
| `admin.license_devices.device_reassignment_request` | Administration / License & Devices | Branches / Device Management | Show request status if available; Owner-only, fully authorized edit handoff navigates to Admin. |
| `admin.access_security.audit_log_view` | Administration / Access & Security | Branches / Device Management | Display only authorized, verified current-branch device events; hide if absent or disallowed. |
| `admin.license_devices.plan_summary` | Administration / License & Devices | Branches / Staff Allocation | Show a staff cap only if a separate trusted policy explicitly provides one; no inferred limit. |
| `admin.business_settings.tax_defaults` | Administration / Business Settings | Branches / Branch Configuration | Read effective current-branch tax defaults; no editing in Branches. |
| `admin.access_security.role_permission_matrix` | Administration / Access & Security | Branches / Staff Allocation | View only authorized role summaries; actual role/plan/branch/function enforcement remains with the owner security service. |
| `employees.staff_directory.employee_profile_view` | Employees / Staff Directory | Branches / Staff Allocation | Employee profile, payroll, and attendance remain with Employees. |
| `branches.staff_allocation.current_roster` | Branches / Staff Allocation | Employees, Administration | View authorized current-branch roster; no employee assignment or transfer request. |
| `branches.branch_configuration.invoice_prefix` | Branches / Branch Configuration | Sales & Billing | View effective prefix only; authorized settings owner manages changes and Sales owns unique numbering. |
| `branches.branch_configuration.allowed_payment_methods` | Branches / Branch Configuration | Cash Handling, Sales | View approved tender options; no setting changes, posting or settlement in Branches. |
| `branches.branch_configuration.service_mode` | Branches / Branch Configuration | Orders & Tables | View approved service modes; Orders owns order/table actions. |
| `inventory.stock_balance.available_to_transfer` | Inventory / Stock Balance | Branches / Stock Transfer | View current-branch stock availability through Inventory, without reserving/moving stock or reading destination stock. |
| `branches.stock_transfer.status_timeline` | Branches / Stock Transfer | Inventory, Purchase, Suppliers | Display permitted transfer status only; acceptance, dispatch and stock posting are outside Branches. |
| `branches.stock_transfer.inbound_inbox` | Branches / Stock Transfer | Returns & Refunds, Inventory | View authorized addressed notices only; no receipt or discrepancy reconciliation action. |
| `dashboard.overview.branch_sales_kpi` | Dashboard / Overview | Branches / Branch Performance | View only current-branch Dashboard KPI with owning-module/function permission and financial privacy guards. |
| `reports.overview.branch_reports_navigation` | Reports & Analytics / Overview | Branches, Assets & Maintenance | Reports owns historical analysis and exports for the current branch. |
| `expenses.overview.branch_expense_summary` | Expenses / Overview | Branches / Branch Performance | Reuse Expenses' local branch aggregate; do not recalculate. |
| `customers.overview.customer_count` | Customers / Overview | Branches (Future Integration) | Keep customer identity and relationship logic in Customers, within this branch. |
| `credit.overview.overdue_summary` | Credit & Dues / Overview | Branches (Future Integration) | Credit owns balances, reminders, dues collection, and settlement; feature namespace requires verification. |
| `assets.overview.branch_asset_health` | Assets & Maintenance / Overview | Branches (Future Integration) | Assets owns branch equipment and maintenance details. |
| `suppliers.overview.supplier_status_summary` | Suppliers / Overview | Branches (Future Integration) | Suppliers/Credit own supplier data and dues; share permitted local branch summaries only. |
| `purchase.overview.branch_purchase_status` | Purchase / Overview | Branches (Future Integration) | Purchase owns resale/ingredient procurement; a transfer is not a purchase. |
| `branches.staff_allocation.temporary_transfer_request` | Branches / Staff Allocation | Employees / Staff Directory, Administration | View status of centrally approved temporary staff transfer requests without foreign roster exposure. |
| `branches.stock_transfer.confirm_dispatch` | Branches / Stock Transfer | Inventory / Stock Ledger | Authorize source-branch outbound transfer dispatch so Inventory posts the outward movement once. |
| `branches.stock_transfer.confirm_receipt` | Branches / Stock Transfer | Inventory / Stock Ledger | Confirm receiving-branch addressed transfer acceptance so Inventory posts the inward movement once. |
| `branches.stock_transfer.receipt_discrepancy` | Branches / Stock Transfer | Dashboard, Inventory, Reports & Analytics, Returns & Refunds | Surface active-branch transfer receipt under/over/damage discrepancies without mutating remote branch ledgers. |

### Ownership Clarifications

- **Stock Transfer:** Branches offers view-only transfer projections. No transfer transaction, authorization, dispatch, receipt or addressed handoff is owned or executed here; Inventory retains stock ledger ownership. Actual transfer workflow owner requires separate approval.
- **Staff Allocation:** Branches displays current-branch roster and status only. Employee profiles/payroll are Employees-owned; assignments, permissions and transfer requests require separately authorized owner workflows.
- **Administration:** Registered module ID is `administration`; canonical owner function prefix is `admin.*`. It owns licensing, device changes/revocation, role permissions, security/audit and governed settings. Administration access/mutations are Owner-only; if Admin is disabled, no Admin-derived Branches content is shown.
- **Dashboard and Reports:** Dashboard owns quick current-branch KPIs and privacy behavior; Reports owns deeper historical analysis and authorized exports. The POS never shows branch comparisons.
- **Credit & Dues:** `credit.*` is a *provisional future-owner namespace*. Customer/supplier dues, collection, reminders and settlement belong there, not in Branches; verify the final key and feature configuration first.
- **Other business modules:** Customers, Suppliers, Cash, Purchase, Orders, Expenses, Assets & Maintenance, and Returns & Refunds own their primary business logic. Branches consumes only permission-safe current-branch summaries or links.

## D. Open Decisions / Conflicts

1. The Administration owner document has been inspected directly and `admin.*` is the approved canonical documentation namespace. Other module cross-references and runtime feature registrations may still require verification.
2. The earlier snapshot note about absent module documentation is outdated. This revision directly cross-checked the Administration owner document. Actual runtime feature registrations still need separate verification.
3. Approved: the registered Administration module ID remains `administration`, but all canonical function references must use the existing owner-document prefix `admin.*`. Do not register aliases. Runtime feature-catalog compatibility remains **Needs Verification**.
4. Canonical key names proposed for Dashboard, Employees, Inventory, Cash, Orders, Reports, and other consumer modules are not all confirmed against finalized owner documentation or the deployed feature catalog: **Needs Verification**.
5. Branch create/edit/deactivate requests are not Branches actions. Any authorized Owner/Admin workflow needs separate approval and a verified central contract.
6. Reassignment, revocation, licensing and reactivation remain Admin/Activation Owner-owned; Branches may show permitted status only. Actual central workflows need separate verification.
7. Staff caps and effective-dated allocation policy still need verification. Device limits must never be used as staff caps, and plan summary is not itself a staff validation function.
8. Transfer execution, cross-branch handoff, approvals, receiving, conflicts, retries and idempotency are not Branches actions. Separate owner approval and strict addressed transfer contracts are still needed.
9. An early suggestion mentioned all-branch comparisons and rankings under Branch Performance. The later strict single-branch rule overrides this: comparison/ranking is **out of scope** for this POS; a future dedicated admin application is a separate project.
10. Branches shows effective settings only. Precedence between centralized and local preferences is an owner-module matter and remains **Needs Verification**.
11. The exact shared privacy-lock contract for sensitive financial KPIs outside Dashboard is not yet verified: **Needs Verification**.
12. The hosted feature-group discussions include Credit, but the target branch currently has no `credit/` feature folder or confirmed matching screen. The final `credit.*` module/feature mapping remains **Needs Verification**.

**Decision status:** These items are not implicitly approved implementation choices. Schema, API contracts, permission precedence and inter-branch transfer data contracts belong to separate planning and approval phases.

## E. Source References and Verification Boundaries

### Files inspected on the existing `v1.0.1` branch

- [`.ai/AGENT_RULES.md`](../../../.ai/AGENT_RULES.md) — approved repository/branch restriction, reuse-first, file-change and commit rules.
- [`.ai/PROJECT_CONTEXT.md`](../../../.ai/PROJECT_CONTEXT.md) — project history and architectural decisions; its early implementation status is older than some current code, so the current source takes precedence.
- [`lib/app.dart`](../../app.dart) — module routing, SQLite-driven visibility and the absence of a dedicated Branches page.
- [`Branches.json`](../../core/database/Data%20Inject/Modules/Branches.json) — stable module ID `branches` and seed metadata.
- [`app_data_provider.dart`](../../core/common/app_data_provider.dart) — module, feature, and local branch-roster read paths.
- [`app_database.dart`](../../core/database/app_database.dart) — active tenant/branch context, branch-scoped roster/feature reads and server-owned branch identity.
- [`database_tables.dart`](../../core/database/database_tables.dart) — reviewed only to verify existing configuration naming; no SQL or schema definition is proposed here.
- [`system_sync.dart`](../../core/system_sync/system_sync.dart) — local application of centrally managed configuration and branch roster.
- [`sub_module_navigation.dart`](../../ui_kit/sub_module_navigation.dart) — reusable Overview-first and tab visibility/navigation behavior.
- [`administration_page.dart`](../administration/administration_page.dart), [`license_devices_page.dart`](../administration/license_devices_page.dart), [`access_security_page.dart`](../administration/access_security_page.dart) — Administration's existing UI ownership and pending controls.
- [`inventory_service.dart`](../inventory/inventory_service.dart) — local branch stock querying and Inventory ownership.
- [`activation_service.dart`](../../activation/activation_service.dart) — device/branch activation binding.

### Relevant project conversations

- **November 21, 2026 — Branches Module Development and subsequent approval:** All seven submodules remain. Branches is read-only; Owner-only Administration editing uses its own screens; canonical Admin keys are reused; disabled owner features hide their content; single-branch isolation prevails.
- **November 21, 2026 — Dashboard Module Overview:** One authorized device branch only; no cross-branch dashboards, reports or all-branches filters in POS.
- **November 21, 2026 — Shared Submodule Template:** Overview first, active tab scrolling, five-second inactivity behavior and proper title visibility.
- **November 19–21, 2026 — System Sync, Administration, Employees, Inventory & Stock, Reports & Analytics, Credit & Dues, Sales & Billing, Orders & Tables, Cash Handling, Returns & Refunds, Suppliers, Customers, Purchase, Expenses, and Assets & Maintenance:** Relevant module ownership discussions; unavailable complete transcripts and final deployed key names are marked **Needs Verification**, not treated as proven.
- [Previously shared Dashboard discussion link](https://chatgpt.com/s/t_6b012f4c23dc819195acb280e40001d0) — topic context only; full contents were not independently verified.
- **Current target-branch audit:** The Administration and Branches Functional Expectation documents were directly compared. Older notes about absent module documents are historical and superseded. This update changes only the existing Branches document.

## F. Document-Only Change Boundary

This is an approved **documentation-only** requirements update. It changes no Dart code, bundled JSON, SQLite/hosting schema, APIs, feature settings, folder structure, other repository or branch. Actual implementation/testing requires separate explicit approval.
