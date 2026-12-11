# KALLAH POS — Orders & Tables Module Functional Expectation

> Repository: `mani-baskar/App_Kallah_POS` · Branch: `v1.0.1` · Module folder: `lib/features/orders/`
>
> Document purpose: Define the functional expectations, current implementation boundary, ownership and shared dependencies of Orders & Tables. Statuses are grounded in inspected code and accessible project discussions; they do not certify runtime, permission or multi-device acceptance.

## A. Module Overview

**Module name:** Orders & Tables. **Canonical module ID:** `orders`. **Purpose:** Manage the life of a branch-local restaurant or takeaway order from intake and table assignment through kitchen visibility, service amendments and handoff into Sales & Billing. Orders must never independently finalize a tax invoice, receive payment, post cash, deduct stock, create a supplier purchase, manage staff payroll, settle credit or post a refund.

**Total existing submodules: 7.** The entry point is `OrdersPage` in `orders_page.dart`, wired into the existing app shell in `lib/app.dart`. The file names and UI tab IDs are verified; the dot-separated feature namespaces below are the required target convention, not proof that Orders currently enforces local feature flags.

| # | Existing submodule | Current UI tab ID | Intended submodule visibility key | Current implementation |
|---|---|---|---|---|
| 1 | Overview | `overview` | `orders.overview` | `orders_overview_page.dart` exists |
| 2 | New Order | `new` | `orders.new_order` | `orders_new_order_page.dart` exists |
| 3 | Live Orders | `live` | `orders.live_orders` | `orders_live_orders_page.dart` exists |
| 4 | Tables & Seating | `tables` | `orders.tables` | `orders_tables_page.dart` exists |
| 5 | Kitchen / KOT | `kitchen` | `orders.kitchen` | `orders_kitchen_page.dart` exists |
| 6 | Order Management | `management` | `orders.management` | `orders_management_page.dart` exists |
| 7 | Order History | `history` | `orders.history` | `orders_history_page.dart` exists |

### Scope, statuses and ownership rules

- **Implemented:** The cited Dart UI/service behavior exists on the inspected branch. This means source-code presence, not verified device execution, end-to-end sync, feature-level access control or deployment.
- **Proposed:** An agreed or necessary functional design expectation whose full UI, authorization, persistence or integration is not yet present.
- **Future:** A later-phase feature or integration needing new accepted business lifecycle, independent service contract or approval.
- **Needs Verification:** A key, owner boundary, historical claim, runtime behavior or reference that was not authoritatively confirmed from the available source. It is **not** an additional implementation status.
- **Branch rule:** Each Orders operational read, action, table assignment, kitchen view and history result is limited to the device's single authorized active branch. No all-branch switcher, comparison, other-branch imports, figures, staff, customers, sales, cash or operational details are allowed. Inter-branch stock transfers remain an exceptional separate Branches/Inventory workflow and may expose only permitted transfer details.
- **Offline-first rule:** Business operations use local encrypted SQLite immediately. Existing `AppDatabase`, `AppDataProvider`, business sync and system configuration sync are reused according to their existing boundaries. Hosting supports backup, synchronization and centrally managed configuration distribution only; it must not become the runtime processor for an order.
- **Single-owner rule:** A function may appear in multiple views, but its canonical key and business implementation belong to exactly one owner module/submodule. For example, `orders.live_orders.send_to_billing` is invoked from both Live Orders and Kitchen, while the actual invoice posting is Sales-owned. No consumer-specific alias function keys are allowed.
- **Visibility rule:** The activated local SQLite module registry determines module visibility: `0 = Hide`, `1 = Show`. Target submodule visibility comes from the local SQLite feature registry, e.g. `orders.new_order`; function visibility comes from the same feature registry, e.g. `orders.new_order.save_open_order`. A value of 0 hides or disables **all** buttons, cards, menus, options, charts, actions, shortcuts, deep links and other entry points for that function. Direct service or deep-link invocation must independently validate device, active branch, role, module, feature and subscription policy; when disallowed, show a suitable access-denied or plan-upgrade explanation, never silently execute. A display flag is not itself a permission.
- **Current visibility gap:** The module-level enabled/device checks exist in `OrdersService`, but per-submodule and per-function feature visibility and authorization are **not** enforced by the seven-tab `OrdersPage`. The bundled module JSON identifies module `orders` but is not the activated source of truth. Feature key publication/activation is a **Proposed** shared integration.
- **UI kit reuse:** The module uses existing `UiSubModuleNavigation` / `UiSubModuleStyle.iconLabelTabs` (Template 03) rather than introducing a new navigation framework. Overview is intended to remain first. Tab reorder UI is present; saving `ui.orders.tabs` through `AppDataProvider` is currently unsupported, so persisted reorder is **Proposed**.
- **Data integrity rule:** A locally OPEN order is not collected revenue, a kitchen-completed job or a stock deduction. Sales alone posts invoice/payment/stock effects. Local row-version checks currently reject known stale edits; strong disconnected-device concurrency, conflict recovery and idempotency require verification.

## B. Submodule Functional Tables

Each table records the canonical key of the business function, including external owners where the Orders UI is only a consumer. An owner/consumer row does not imply the integration is implemented.

### 1. Overview

**Purpose:** Provide a quick operational snapshot of the authorized branch's current orders and seating without reproducing Dashboard analytics.

**Existing UI tab ID:** `overview`. **Submodule visibility key:** `orders.overview` (**target feature configuration; enforcement Proposed**). **Current file:** `lib/features/orders/orders_overview_page.dart`.

**Display items:** Running-order count; occupied and free table counts; open-order estimated value; recent running-order cards; navigation to Live Orders or Tables.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Orders overview workspace, running-order count, provisional value & quick navigation | Intention: Provide the active-branch Orders & Tables operational snapshot and tab navigation. Covers displaying persisted OPEN order count, provisional unbilled order value (distinct from posted Sales revenue), recent running order cards, and direct navigation to Live Orders or Tables. | `orders.overview.active_orders_count` | Orders & Tables / Overview | Orders Overview; Branches / Branch Performance; Dashboard; Live Orders; Tables & Seating | OrdersService.load local order snapshot -> open count -> read-only tiles. | Implemented |
| Occupied & free active table occupancy counts | Intention: Summarize real-time dining table availability for the active branch. Covers counting active tables linked to an OPEN order (Occupied) versus active tables without an OPEN order (Free), excluding inactive tables. | `orders.overview.occupied_tables_count` | Orders & Tables / Overview | Orders Overview; Tables & Seating; Dashboard | OrdersService.load table occupancy -> count; no independent occupancy ledger. | Implemented |
| Pending order breakdown | Intention: Separate new, acknowledged, preparation and ready counts only when genuine persisted states exist Covers: Kitchen lifecycle source -> distinct status counts; no fabricated state. | `orders.overview.pending_order_breakdown` | Orders & Tables / Overview | Kitchen / KOT; Dashboard | Kitchen lifecycle source -> distinct status counts; no fabricated state. | Future |
| Delayed preparation alerts & active order-mode mix (dine-in/takeaway/parcel/delivery) | Intention: Highlight service delays and break down active orders by service mode. Covers flagging orders exceeding configured preparation/service time targets and summarizing active counts across dine-in, takeaway, parcel, token, and delivery modes. | `orders.overview.delayed_order_alert` | Orders & Tables / Overview | Kitchen / KOT; Live Orders; Dashboard; New Order; Reports & Analytics | Approved service targets + local order timestamps -> delayed state -> alert. | Proposed |

### 2. New Order

**Purpose:** Capture and revise an unbilled order locally, including its items, quantities and optional table, without posting payment or consuming stock.

**Existing UI tab ID:** `new`. **Submodule visibility key:** `orders.new_order` (**target feature configuration; enforcement Proposed**). **Current file:** `lib/features/orders/orders_new_order_page.dart`.

**Display items:** Create/edit heading; table or no-table selector; item search; product unit/price; increment/decrement controls; estimated amount; save and cancel-edit actions.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| New/edit order form, available table selector & no-table takeaway entry | Intention: Open the branch-local order intake form and assign an available dining table or takeaway mode. Covers launching the new/edit order form, selecting only active unoccupied tables (or retaining the order's current table on edit), and allowing no-table parcel/takeaway orders. | `orders.new_order.select_table` | Orders & Tables / New Order | New Order; Live Orders; Tables & Seating; Kitchen / KOT | Current-branch table snapshot -> guarded table selection -> local save. | Implemented |
| Menu search, item selection, quantity adjustment & provisional total preview | Intention: Assemble order lines from the active branch's sellable Inventory items and preview estimated totals. Covers filtering loaded menu items by name/code, selecting items with unit/price display, incrementing/decrementing quantities, and calculating provisional line/order totals. | `orders.new_order.select_product` | Orders & Tables / New Order | Inventory / Products; New Order; Live Orders; Sales & Billing | Local Inventory/branch item data -> Orders selection; shared lookup service consolidation is pending. | Implemented |
| Save new/edited OPEN order atomically, load for edit & cancel without write | Intention: Persist unbilled OPEN orders durably in local SQLite with optimistic version protection. Covers saving new or revised OPEN orders atomically (without deducting stock or posting revenue), rehydrating existing OPEN orders for editing, and canceling edits cleanly. | `orders.new_order.save_open_order` | Orders & Tables / New Order | Live Orders; Kitchen / KOT; Overview; Sales & Billing; Order Management; New Order | OrdersService.saveOrder -> local durable order and lines -> existing change capture. | Implemented |
| Service-mode picker, cooking instructions, add-on customizations & fractional quantities | Intention: Capture rich restaurant/takeaway order specifications and preparation notes. Covers selecting branch-enabled service modes (dine-in/takeaway/parcel/token/delivery), recording per-item cooking instructions (e.g., less sugar, extra spice), applying Inventory-backed add-ons, and entering unit-permitted decimal quantities. | `orders.new_order.item_instructions` | Orders & Tables / New Order | Branches / Branch Configuration; Kitchen / KOT; Live Orders; Inventory / Products; Sales & Billing; Inventory / Categories & Units | Staff-entered instruction -> persistent order context -> authorized kitchen ticket. | Proposed |
| Customer selection link | Intention: Reuse Customers' own identity search or selection, without duplicating customer creation Covers: Customer-owned branch-scoped identity lookup -> optional order association; no parallel master. | `customers.customer_directory.name_and_phone_search` | Customers / Customer Directory | New Order; Sales & Billing; Customers | Customer-owned branch-scoped identity lookup -> optional order association; no parallel master. | Proposed |
| Delivery fulfillment details & staff-verified table QR order intake | Intention: Support delivery/collection metadata and authenticated table-QR customer order requests. Covers capturing promised delivery/pickup times and customer address snapshots and reviewing/accepting table-QR order requests locally. | `orders.new_order.delivery_fulfillment` | Orders & Tables / New Order | Customers / Customer Directory; Live Orders; Kitchen / KOT; Tables & Seating; Future Customer Ordering | Approved mode + optional customer address -> local order fulfillment record; no external delivery claim. | Future |

### 3. Live Orders

**Purpose:** Display and safely change unbilled OPEN orders and hand them to the Sales-owned billing workflow.

**Existing UI tab ID:** `live`. **Submodule visibility key:** `orders.live_orders` (**target feature configuration; enforcement Proposed**). **Current file:** `lib/features/orders/orders_live_orders_page.dart`.

**Display items:** OPEN order cards; order number; table or takeaway label; current amount; Items; Edit; Send to Billing.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Live OPEN orders board, line inspection, edit launch & stale-version guard | Intention: Monitor and revise active unbilled orders in the current branch safely. Covers listing OPEN orders with table/takeaway context, inspecting saved line items, launching the order editor, and rejecting stale concurrent local edits via row-version checks. | `orders.live_orders.running_order_list` | Orders & Tables / Live Orders | Orders Overview; Kitchen / KOT; Order Management; Live Orders; Order History; New Order; Administration / Backup & Sync | OrdersService.load -> OPEN order filter -> actionable list. | Implemented |
| Confirmed Send-to-Billing handoff (OPEN order to Sales held DRAFT) | Intention: Hand off an unbilled OPEN order from Live Orders or Kitchen into Sales & Billing's held DRAFT queue after explicit user confirmation, leaving final tax, discount, payment collection, and stock posting exclusively to Sales. | `orders.live_orders.send_to_billing` | Orders & Tables / Live Orders | Sales & Billing / Hold & Recurring; Kitchen / KOT; Overview; Live Orders | Confirmation -> OrdersService.sendToBilling -> Sales-owned resumable draft. | Implemented |
| Live order search/filter, rush priority, prep hold/resume, amendment reasons & multi-device refresh | Intention: Control active service execution, kitchen prioritization, and post-submission item amendments. Covers filtering live orders by table/mode/waiter/status, marking rush priority, pausing/resuming kitchen prep, requiring reasons for post-KOT item reductions, and refreshing across branch devices. | `orders.live_orders.search_and_filter` | Orders & Tables / Live Orders | Live Orders; Kitchen / KOT; Order Management; New Order; Administration / Backup & Sync | Local branch order list and verified metadata -> user-selected filters. | Proposed |

### 4. Tables & Seating

**Purpose:** Maintain the current branch's restaurant table master and occupancy derived from running orders; distinguish configured metadata from reservations.

**Existing UI tab ID:** `tables`. **Submodule visibility key:** `orders.tables` (**target feature configuration; enforcement Proposed**). **Current file:** `lib/features/orders/orders_tables_page.dart`.

**Display items:** Add Table button; table cards; table code/name; floor/area label; seating capacity; Free/Occupied/Inactive status; edit dialog and active toggle.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Branch table directory, area/seating capacity & OPEN-order derived occupancy | Intention: Display the active branch's dining tables and real-time occupancy derived from running orders. Covers listing table codes/names, floor/area labels, positive seating capacities, and Free/Occupied/Inactive status. | `orders.tables.table_directory` | Orders & Tables / Tables & Seating | Tables & Seating; New Order; Overview; Kitchen / KOT | OrdersService.load -> local table master -> cards. | Implemented |
| Create, edit & activate/deactivate table with unique-code & Owner/Manager guard | Intention: Allow authorized Owners/Managers to maintain the branch table master safely. Covers adding and editing tables, enforcing unique active table codes within the branch, verifying Owner/Manager device role, and blocking deactivation while a table has an OPEN order. | `orders.tables.create_table` | Orders & Tables / Tables & Seating | Administration; New Order; Tables & Seating; Live Orders; Administration / Data Management; Administration / Access & Security | Add dialog -> OrdersService.saveTable -> local table master. | Implemented |
| Floor/zone map, party-size capacity check, dwell-time timer & multi-table combine | Intention: Enhance dining-room floor management for larger parties and table turnover monitoring. Covers visual floor/zone grouping, party-size vs seat-capacity warnings, occupied table dwell timers, and combining physical tables for large parties. | `orders.tables.floor_plan` | Orders & Tables / Tables & Seating | New Order; Branches / Branch Configuration; Reservations; Overview; Order Management | Local area layout preferences -> floor visualization; must not imply location tracking. | Proposed |
| Table reservation booking lifecycle & branch-bound table QR enrollment | Intention: Support advance guest table reservations and tamper-resistant table QR identifiers. Covers booking/confirming/canceling/seating branch table reservations and generating revocable branch-bound table QR codes. | `orders.tables.table_reservations` | Orders & Tables / Tables & Seating | New Order; Customers; Future Booking Service; Future Customer Ordering | Approved reservation request -> local branch seating allocation; no live reservation claim yet. | Future |
| Bulk table master handoff | Intention: Extend Administration's common import workflow to table master with Orders-owned business validation. Covers: current importer does not support tables (Common CSV/XLSX review -> Orders table-specific validation -> approved local import; extension not implemented). | `admin.data_management.confirm_local_import` | Administration / Data Management | Tables & Seating; Administration / Data Management | Common CSV/XLSX review -> Orders table-specific validation -> approved local import; extension not implemented. | Proposed |

### 5. Kitchen / KOT

**Purpose:** Give kitchen operators visibility into OPEN orders while preserving a clear distinction between an existing read-only ticket preview and a future persisted KOT lifecycle.

**Existing UI tab ID:** `kitchen`. **Submodule visibility key:** `orders.kitchen` (**target feature configuration; enforcement Proposed**). **Current file:** `lib/features/orders/orders_kitchen_page.dart`.

**Display items:** Open-order ticket previews; table/takeaway context; expandable saved line details; Ready / Send to Billing handoff button (currently only a billing handoff).

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Kitchen OPEN-order ticket queue preview & expandable line details | Intention: Provide kitchen operators with an immediate read-only view of running branch orders and line quantities. Covers listing active OPEN orders as kitchen cards and expanding saved item names, units, and quantities. | `orders.kitchen.ticket_queue_preview` | Orders & Tables / Kitchen / KOT | Kitchen / KOT; Live Orders | Branch-local OPEN orders -> expandable ticket list. | Implemented |
| KOT acknowledgment, preparation status lifecycle (Queued/Preparing/Ready) & prep timer | Intention: Track genuine kitchen preparation progress from station acceptance to food readiness. Covers recording station ticket acknowledgment, transitioning queued/preparing/partial-ready/ready/served states, and tracking preparation elapsed time against service targets. | `orders.kitchen.preparation_status` | Orders & Tables / Kitchen / KOT | Live Orders; Overview; Dashboard; Reports; Order Management | Authorized kitchen state transition -> local order lifecycle -> consumers. | Future |
| Versioned KOT dispatch generation, kitchen station routing & KOT print/reprint | Intention: Issue traceable Kitchen Order Tickets (KOT) routed to preparation stations and printed via shared printer profiles. Covers idempotent versioned KOT generation on order submission/amendment, station routing (e.g., hot kitchen, beverage, bakery), and printing/reprinting with reprint badges. | `orders.kitchen.generate_kot` | Orders & Tables / Kitchen / KOT | New Order; Kitchen / KOT; Order History; Inventory / Products; Administration; Administration / Business Settings; Branches / Branch Configuration | Submitted order snapshot -> uniquely traceable kitchen dispatch. | Proposed |
| Printer setup reuse | Intention: Use the Administration-owned print configuration. Covers: Orders must not create a second printer-settings engine (Authorized device print profile -> Orders KOT print consumer; owner settings currently proposed). | `admin.business_settings.printer_setup` | Administration / Business Settings | Kitchen / KOT; Sales & Billing | Authorized device print profile -> Orders KOT print consumer; owner settings currently proposed. | Proposed |

### 6. Order Management

**Purpose:** Control exceptional changes to running orders, table reassignment and supervised service actions without taking ownership of invoices, stock or cash.

**Existing UI tab ID:** `management`. **Submodule visibility key:** `orders.management` (**target feature configuration; enforcement Proposed**). **Current file:** `lib/features/orders/orders_management_page.dart`.

**Display items:** Current OPEN order list; assigned table label; Transfer button; transfer/unassign selection dialog; notices for unsupported merge/split and authorization workflows.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Service management list, transfer order to free table, unassign table & safety guard | Intention: Reassign an active OPEN order to another free table or convert it to no-table takeaway safely. Covers listing manageable OPEN orders, moving an order to an active unoccupied table or unassigning its table, and rejecting inactive/occupied targets or stale versions. | `orders.management.table_transfer` | Orders & Tables / Order Management | Order Management; Live Orders; Tables & Seating; Kitchen / KOT; New Order; Administration / Access & Security | Select free table -> OrdersService.transferOrder -> guarded local update. | Implemented |
| Merge compatible running orders, split order lines/guests & maintain table consistency | Intention: Combine or divide unbilled running orders while preserving item provenance and coherent table occupancy. Covers merging selected OPEN orders, splitting quantities/guests into child OPEN orders without duplicating charges, and keeping table-to-order links atomic. | `orders.management.merge_orders` | Orders & Tables / Order Management | Live Orders; Sales & Billing; Tables & Seating; New Order | Authorized merge request -> one active order with original references and audit trail. | Proposed |
| Cancel unbilled order/line, reason catalog, supervisor approval, audit & conflict resolution | Intention: Govern pre-billing order and item cancellations with mandatory reasons, supervisor oversight, and audit trails. Covers canceling unbilled OPEN orders or submitted kitchen items (distinct from post-sale Returns), requiring reason codes and supervisor approval for late-stage voids, logging service audits, and resolving multi-device sync conflicts. | `orders.management.cancel_open_order` | Orders & Tables / Order Management | Live Orders; Kitchen / KOT; Returns & Refunds; New Order; Sales & Billing; Administration; Reports; Administration / Access & Security; Employees; Reports & Analytics; Administration / Backup & Sync | Current OPEN order + reason + permission -> local cancellation and audit. | Proposed |
| Assign waiter | Intention: Assign a branch-authorized on-duty waiter and retain change history. Covers: Employees owns the staff and shift master (Employees-owned eligible staff roster -> Orders assignment -> local order audit). | `orders.management.waiter_assignment` | Orders & Tables / Order Management | Live Orders; Employees / Staff Directory; Kitchen / KOT | Employees-owned eligible staff roster -> Orders assignment -> local order audit. | Proposed |

### 7. Order History

**Purpose:** Allow staff to review locally retained order records from this branch while leaving invoice/receipt history and detailed analytics to Sales and Reports.

**Existing UI tab ID:** `history`. **Submodule visibility key:** `orders.history` (**target feature configuration; enforcement Proposed**). **Current file:** `lib/features/orders/orders_history_page.dart`.

**Display items:** Historical order cards; order number; current record status; last table label; provisional/final recorded amount; click-to-inspect line dialog.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Orders-origin history register, status labels (DRAFT/POSTED/VOID), line inspection & search/filter | Intention: Browse and filter historical non-OPEN orders originating in Orders & Tables for the active branch. Covers listing Orders-origin records (excluding ordinary counter sales), displaying accurate DRAFT/POSTED/VOID status, inspecting saved lines, and filtering by date, mode, table, and customer. | `orders.history.order_list` | Orders & Tables / Order History | Order History; Customers; Reports & Analytics; Sales & Billing; Returns & Refunds | Local Orders-origin record filter -> branch-scoped history list. | Implemented |
| Order lifecycle timeline, Sales invoice trace, cancellation audit, KOT timings & staff attribution | Intention: Provide complete operational traceability for historical orders from intake to billing handoff or cancellation. Covers viewing chronological order/KOT/transfer events, tracing converted orders to Sales invoices, reviewing cancellation reasons/approvers, inspecting kitchen prep durations, and viewing waiter attribution. | `orders.history.lifecycle_timeline` | Orders & Tables / Order History | Live Orders; Kitchen / KOT; Order Management; Sales & Billing / History; Returns & Refunds; Administration; Reports; Reports & Analytics; Employees / Incentives & Performance | Verified service events -> chronological local timeline; absent data shown as unavailable. | Proposed |
| Customer order history | Intention: Display only this branch's permitted orders for a selected customer profile and hide unauthorized customer data Covers: Customers-owned selected identity -> branch-scoped Orders history -> consumer link. | `orders.history.customer_order_history` | Orders & Tables / Order History | Customers / Customer Directory; Sales & Billing | Customers-owned selected identity -> branch-scoped Orders history -> consumer link. | Future |
| Returns and refund navigation | Intention: Deep-link a posted order's invoice into Returns & Refunds, which alone validates reversal and stock disposition Covers: Orders-origin posted sale reference -> Returns-owned authorization and refund workflow. | `orders.history.returns_handoff` | Orders & Tables / Order History | Returns & Refunds; Sales & Billing | Orders-origin posted sale reference -> Returns-owned authorization and refund workflow. | Future |
| Owner reports handoff | Intention: Open Reports & Analytics filtered to this branch's permitted order facts, rather than generating a second advanced report engine Covers: Orders local history filter -> Reports-owned metrics and export. | `orders.history.reports_handoff` | Orders & Tables / Order History | Reports & Analytics; Dashboard | Orders local history filter -> Reports-owned metrics and export. | Future |


## C. Cross-Module Dependency Matrix

There are **28 documented owner/consumer interactions**. These are contracts, not evidence that all proposed/future modules are implemented. Existing owner-document keys are preserved; rows explicitly marked provisional require reconciliation before activation.

| Function Key | Owner | Consumers | Expected Interaction |
|---|---|---|---|
| `orders.overview.active_orders_count` | Orders & Tables / Overview | Branches / Branch Performance; Dashboard | Authorized current-branch open-order total reused in summary views. |
| `orders.live_orders.send_to_billing` | Orders & Tables / Live Orders | Sales & Billing / Hold & Recurring; Kitchen / KOT | Handoff produces a held draft only; Sales owns invoice posting, taxes, collection and stock validation. |
| `orders.new_order.select_product` | Orders & Tables / New Order | Inventory / Products; Inventory / Stock Balance | Orders presents a selector while Inventory maintains product identity and sellability policy. |
| `inventory.products.product_lookup` | Inventory & Stock / Products | New Order; Kitchen / KOT; Purchase; Sales | Reuse future canonical Inventory lookup service; currently Orders reads local product references through OrdersService. |
| `inventory.stock_balance.sale_availability_check` | Inventory & Stock / Stock Balance | Sales & Billing; New Order; Live Orders | Sales validates sellability at posting, not when an OPEN order is first saved. |
| `inventory.stock_balance.reserved_available_quantity` | Inventory & Stock / Stock Balance | New Order; Sales & Billing; Order Management | Future order-reservation policy determines committed vs available quantities; no implicit stock reservation. |
| `customers.customer_directory.name_and_phone_search` | Customers / Customer Directory | New Order; Sales & Billing | Customer-owned local lookup for optional order association; Orders must not clone identity master. |
| `customers.customer_directory.addresses_and_preferred_address` | Customers / Customer Directory | New Order / Delivery | Reuse permitted local address for future delivery mode; customer privacy remains Customers-owned. |
| `employees.overview.on_duty_now` | Employees / Overview | Order Management; Live Orders | Consume authorized current-branch duty roster for eligible waiter assignment. |
| `employees.staff_directory.employee_profile_view` | Employees / Staff Directory | Order History; Order Management | Follow protected staff profile link, not HR data replication. |
| `branches.branch_configuration.service_mode` | Branches / Branch Configuration | New Order; Tables & Seating | Approved branch-level available order modes drive Orders UI, not Orders-owned configuration copies. |
| `branches.branch_configuration.opening_hours` | Branches / Branch Configuration | Tables & Seating; New Order; Overview | Future scheduling and reservation limits consume branch hours. |
| `branches.branch_configuration.printer_binding` | Branches / Branch Configuration | Kitchen / KOT; Sales & Billing | Proposed branch-specific binding; reconcile with Administration's general printer setup. |
| `admin.business_settings.printer_setup` | Administration / Business Settings | Kitchen / KOT; Sales & Billing | Shared print destination and paper setup; Orders owns ticket output, not setup. |
| `admin.data_management.confirm_local_import` | Administration / Data Management | Tables & Seating; Inventory; Customers | Common local XLSX/CSV import approval; table-specific import adapter remains unimplemented. |
| `admin.backup_sync.business_sync_queue` | Administration / Backup & Sync | Live Orders; Overview; Kitchen / KOT | Reuse existing business sync state without implementing a second Orders network synchronizer. |
| `admin.backup_sync.sync_conflict_review` | Administration / Backup & Sync | Order Management; Live Orders | Show conflict metadata and delegate business reconciliation back to Orders. |
| `orders.management.waiter_assignment` | Orders & Tables / Order Management | Live Orders; Employees / Incentives & Performance | Orders owns assignment history; Employees owns staff identity and payroll attribution rules. |
| `orders.history.customer_order_history` | Orders & Tables / Order History | Customers / Customer Directory | Customers links into branch-scoped Orders history using one Orders-owned key. |
| `orders.history.returns_handoff` | Orders & Tables / Order History | Returns & Refunds; Sales & Billing | For posted invoices only; Returns owns refunds, reversal approvals and item disposition. |
| `orders.history.reports_handoff` | Orders & Tables / Order History | Reports & Analytics; Dashboard | Reports owns trends, exports and comparatives over one authorized branch. |
| `orders.kitchen.generate_kot` | Orders & Tables / Kitchen / KOT | Administration / Business Settings; Branches / Branch Configuration | Future KOT output consumes shared profile; separate printing engines prohibited. |
| `orders.tables.table_reservations` | Orders & Tables / Tables & Seating | Customers; Future Booking Service | Future appointment/seat booking produces authorized branch-local table allocation. |
| `credit.accounts.customer_outstanding` | Credit & Dues / Customer Credits & Supplier Dues (provisional owner key) | Sales & Billing; Customers; Order History | Credit owns receivable balance and follow-up; Orders may only show owner-produced indicators. |
| `sales.billing.post_bill` | Sales & Billing / New Billing (provisional key) | Orders / Live Orders; Cash Handling; Inventory | Sales resumes a handed-off draft, validates final totals and posts invoice exactly once. |
| `cash.payments.record_sale_collection` | Cash Handling / Cash In / Out (provisional key) | Sales & Billing; Orders / History | Cash owns drawer settlement linkage; Orders creates no cash movement. |
| `returns.refunds.process_refund` | Returns & Refunds / Refunds (provisional key) | Orders / History; Sales & Billing; Inventory | Returns owns posted-sale reversal and refund decision; Orders offers only a link. |
| `reports.orders.fulfillment_analysis` | Reports & Analytics / Order Analysis (provisional key) | Orders / History; Dashboard | Reports owns cross-period order analytics, restricted to active branch. |

### Responsibility boundaries and future integration

- **Sales & Billing:** Owns posted invoices, GST/taxes, discounts, invoice number, payment collection, receipt/WhatsApp sharing and final Sales history. Orders owns OPEN order entry and the guarded handoff to a Sales-held draft. Ordinary Sales bills and Orders-origin bills remain distinguishable.
- **Inventory & Stock:** Owns product codes, units, active-branch pricing/sellability, balance, ingredient consumption, stock adjustment and stock ledger. Orders may select products, but cannot silently reserve/deplete stock or create a second master; a future inventory reservation policy must be explicitly approved.
- **Customers:** Owns customer profiles, identity validation, contact permissions, addresses and loyalty/feedback. Orders may associate a locally authorized customer with a single-branch order and expose its own customer-filtered history, without duplicating profile management.
- **Employees:** Owns roster, attendance, payroll, incentives and protected identity. Orders owns waiter-to-order assignment once the on-duty person is validated; Employee incentives may consume verified completed-order actor references without modifying orders.
- **Administration / Branches:** Administration owns generic import flow, access policy, synced feature visibility, device printing defaults, backup and sync review; Branches owns the current branch's operational preferences and equipment binding. Orders owns table master/business validation and KOT issuance. Printer configuration ownership overlap needs resolution.
- **Cash Handling / Credit & Dues:** Cash owns drawer movement and shift reconciliation; Credit owns customer/supplier due balances, reminders and verified collection lifecycle. Neither belongs to Orders. The Sales posting/payment flow is the gateway to these owners.
- **Returns & Refunds:** Owns original-invoice-linked return eligibility, credit notes, refunds and stock disposition after an invoice is posted. Order cancellation before billing and post-sale refund must be separate, audited operations.
- **Purchase / Suppliers / Expenses / Assets & Maintenance:** Purchase and Suppliers manage procurement, goods, suppliers and sourcing; Expenses manages business costs; Assets manages equipment maintenance. Orders may display shared product, kitchen equipment readiness or service availability via owner APIs/services, never create another ledger.
- **Dashboard / Reports & Analytics:** Dashboard summarizes active-branch running-order status and alerts; Reports owns advanced historical analysis, drilldown and exports. Neither should own order changes. Historical cross-branch comparisons are outside the POS app.
- **Future Integration — customer QR ordering, booking service, kitchen stations, KOT printers, delivery and remote device order entry:** Accept branch-authorized inputs into local processing, with explicit consent, permissions and conflict handling. None is production-ready solely because a future consumer is identified here.

## D. Functional, Visibility and Architecture Acceptance Criteria

1. **Module visibility:** With local module state `orders = 0`, hide navigation, shortcuts, deep-link entry points and all Orders screens. With `orders = 1`, display only permitted submodules and functions; enabled must not bypass role/plan checks.
2. **Submodule/function visibility:** With a feature key set to 0, its entire UI/action surface is absent or disabled in every consumer, including Overview shortcuts, Kitchen duplicates, mobile and Windows UI. Reuse the same owner key when consumed in another module. Direct calls remain independently denied.
3. **Authorization:** Every mutating action validates the active authorized branch, current device, authenticated actor and applicable role/subscription policy before local commit. A Manager/Owner-only table master operation must reject a lower role even if a screen is directly invoked. Missing centrally distributed policy fails safely.
4. **Offline order capture:** With no internet, a permitted user can create an OPEN order locally, inspect lines and navigate its current table. Existing business synchronization retries later; no remote database call is required for initial save.
5. **No premature inventory or cash impact:** Creating, editing, transferring or canceling an OPEN order must not create a posted invoice, recorded sale, stock deduction or payment. Posting through Sales uses Inventory's current-branch validations and prevents duplicate effects.
6. **Table lifecycle:** Only current-branch active tables may be selected. Locally known occupied tables cannot be independently assigned twice; changing and deactivating a busy table is blocked. Simultaneous offline device edits require a documented, tested reconciliation policy before asserting global uniqueness.
7. **Handoff and billing:** A guarded OPEN-to-DRAFT handoff is visible to Sales' held-bill workflow. Sales must own the final tax, discounts, payments, receipt and stock posting. Duplicate clicking, retry or sync must not post twice.
8. **Kitchen honesty:** A read-only ticket preview may be shown now; Ready, Preparing, Printed and Delivered are unavailable until their actual lifecycle exists. The current Kitchen handoff button must not be used as proof of food readiness.
9. **Order changes:** Saved item edits and table transfer reject stale known local versions with a useful refresh message. Future merge/split/cancel actions require actor, reason, state guards, billing reconciliation and audit.
10. **Owner-key reuse:** Inventory product lookup, Customers profile search, Employee on-duty roster, Administration import/printer, Branches service modes, Sales billing, Cash collections, Credit ledger, Returns refunds and Reports analytics cannot be duplicated under Orders feature keys.
11. **Data protection:** Staff and customer personal data follows the owner modules' local access rules; no branch-wide or tenant-wide discovery from Orders. The active branch scope holds for every list, details dialog, search, export and sync operation.
12. **Configuration:** Table import is not considered done until the existing Administration engine supports a separately approved Orders table adapter. Orders tab reorder persistence is not considered done until the shared provider supports `ui.orders.tabs`.
13. **Cross-platform and quality:** Verify Flutter analyzer, Android/Windows builds, schema compatibility, local reopen persistence, branch isolation, permissions, disabled feature keys, role failures, handoff, duplicate attempts, real-device offline behavior and multi-device sync. No such test execution is claimed by this document.
14. **No unauthorized extensions:** Future submodules, folders, keys, storage migrations or API/admin edits require separate approval. This document is a specification only and authorizes no implementation outside the single documentation file.

## E. Open Decisions / Conflicts / Needs Verification

1. NV-01 — The seven Orders tabs are hardcoded in OrdersPage; `app_features` submodule/function 0/1 visibility is not currently read or enforced. Final feature catalog keys and gating adapter require owner approval and verification.
2. NV-02 — `AppDataProvider` implements `ui.inventory.tabs` and `ui.sales.tabs`, but not `ui.orders.tabs`. Drag reorder appears in UI, yet persistent Orders tab order is not implemented; do not represent it as persistent.
3. NV-03 — OrdersService guards module, device and branch identity; table-master writes additionally verify a Manager/Owner device. Per-function actor authorization, plan gates and direct invocation restrictions are not generally enforced for other order actions.
4. NV-04 — The local occupied-table check does not prove simultaneous uniqueness across disconnected devices. Reconciliation, inter-device conflict policy, retry idempotency and lost-update handling require multi-device verification.
5. NV-05 — Actual kitchen KOT acknowledgment, preparation stages, partial readiness, station routing and printer success states are absent. The currently labeled Ready / Send to Billing action only hands an order to Sales as a DRAFT; readiness must not be inferred.
6. NV-06 — Order type is currently inferred from whether a table is selected; parcel, takeaway, token, delivery and dine-in classifications, delivery address and customized preparation instructions are not separately verified as persistent.
7. NV-07 — Table reservation, floor plan, combine tables, guest count, occupancy start and table QR registration are not implemented; their operation and responsible booking integration require separate approval.
8. NV-08 — Order cancellation, line-level void, split/merge, supervisor approval, waiter assignment and detailed action audit require approval of workflow, permissions and immutable lifecycle semantics.
9. NV-09 — The Administration import engine is implemented for other master types, but the Tables import type, column mapping and Orders business validation are not yet present. `admin.data_management.confirm_local_import` must not be described as an implemented table import.
10. NV-10 — Sales and Orders share draft handoff, but an end-to-end Android/Windows round trip of order creation -> draft -> resumed invoice -> stock effects -> payment has not been runtime verified here; duplicate financial action protection needs tests.
11. NV-11 — The active-branch scope is mandatory for every feature and sync event; future reservation, QR, supplier and booking integrations must not surface another branch's operational data. Exceptions for approved inter-branch stock transfer are owned outside Orders.
12. NV-12 — Purchase, Suppliers, Customers, Employees, Branches, Administration and Inventory owner docs were accessible. Sales, Dashboard, Cash, Returns, Reports, Expenses, Assets and Credit & Dues owner Functional Expectation documents were not all available as repository files at inspection time.
13. NV-13 — Sales, Cash, Returns, Reports and Credit matrix keys explicitly marked provisional must be reconciled against authoritative owner feature catalogs before enabling consumer navigation or permissions.
14. NV-14 — Customer documents use both `customers.customer_directory.add_customer` and `customers.customer_directory.add_customer` in different places; choose one Customers-owned canonical key rather than copying either into Orders.
15. NV-15 — Branch-specific printer binding and Administration's printer setup overlap in presentation; define owner boundaries so Orders only consumes printing configuration and owns KOT ticket issuance.
16. NV-16 — `OrdersSnapshot.history` is a retained non-OPEN Orders-origin list, not a complete restaurant fulfillment audit. A billing POSTED state must not be presented as kitchen-delivered or served without an independent confirmed service event.
17. NV-17 — Only code inspection was performed for this documentation; Flutter analyzer, Windows/Android device build, real printer behavior, two-device sync and permission-regression tests were not run as part of this documentation-only change.

## F. Source References and Verification Scope

### Source code verified on the requested branch

- [`orders_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_page.dart) — current Orders implementation and its supported behavior.
- [`orders_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_service.dart) — current Orders implementation and its supported behavior.
- [`orders_overview_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_overview_page.dart) — current Orders implementation and its supported behavior.
- [`orders_new_order_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_new_order_page.dart) — current Orders implementation and its supported behavior.
- [`orders_live_orders_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_live_orders_page.dart) — current Orders implementation and its supported behavior.
- [`orders_tables_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_tables_page.dart) — current Orders implementation and its supported behavior.
- [`orders_kitchen_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_kitchen_page.dart) — current Orders implementation and its supported behavior.
- [`orders_management_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_management_page.dart) — current Orders implementation and its supported behavior.
- [`orders_history_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_history_page.dart) — current Orders implementation and its supported behavior.
- [`lib/app.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/app.dart) — existing Orders and Sales app-shell routing; module visibility is provided by the shared module catalog.
- [`lib/features/sales/sales_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_page.dart), [`sales_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_service.dart), [`sales_hold_recurring_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_hold_recurring_page.dart) — Sales-held draft, resumed billing and final payment responsibilities.
- [`lib/core/common/app_data_provider.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/app_data_provider.dart) — module/feature reads and currently supported UI tab order resource names; demonstrates missing Orders preference persistence.
- [`lib/core/common/sync_engine.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/sync_engine.dart), [`lib/core/system_sync/system_sync.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/system_sync/system_sync.dart) — existing separation of business sync and centrally managed configuration sync.
- [`lib/core/database/app_database.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/app_database.dart) — local encrypted database lifecycle and activated branch/device identity, cited only for architecture.
- [`Orders & Tables.json`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/Data%20Inject/Modules/Orders%20%26%20Tables.json) — bundled module metadata identifying the module ID `orders`; this is not proof of runtime feature-key enforcement.
- [`lib/ui_kit/sub_module_navigation.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/ui_kit/sub_module_navigation.dart) — shared navigation/reorder component reused by Orders.

### Related existing Functional Expectation documents cross-referenced

- [administration Functional Expectation](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/Functional%20Expectation.md) — read-only source for ownership boundaries, proposed keys and shared integration responsibilities.
- [branches Functional Expectation](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/branches/Functional%20Expectation.md) — read-only source for ownership boundaries, proposed keys and shared integration responsibilities.
- [inventory Functional Expectation](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/Functional%20Expectation.md) — read-only source for ownership boundaries, proposed keys and shared integration responsibilities.
- [purchase Functional Expectation](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/purchase/Functional%20Expectation.md) — read-only source for ownership boundaries, proposed keys and shared integration responsibilities.
- [suppliers Functional Expectation](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/suppliers/Functional%20Expectation.md) — read-only source for ownership boundaries, proposed keys and shared integration responsibilities.
- [customers Functional Expectation](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/customers/Functional%20Expectation.md) — read-only source for ownership boundaries, proposed keys and shared integration responsibilities.
- [employees Functional Expectation](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/employees/Functional%20Expectation.md) — read-only source for ownership boundaries, proposed keys and shared integration responsibilities.

The source folders for Dashboard, Sales, Cash, Returns & Refunds, Reports & Analytics, Expenses and Assets & Maintenance did not contain equivalent owner `Functional Expectation.md` files during this check. Credit & Dues was discussed as a separate module but did not have a verified direct `lib/features/credit/` folder/document in the inspected tree. These missing owner references remain **Needs Verification**, not invented sources.

### Related project conversations and approved decisions

- **Orders & Tables Module Development (current project conversation; November 21, 2026):** Approved seven-submodule ownership, Template 03, reuse of existing local storage/navigation, single-branch behavior, table and kitchen previews, billing handoff, and explicitly deferred advanced operations.
- **Sales & Billing Module Development (November 21, 2026):** Invoice posting, held drafts, payment/receipt and Sales history remain Sales-owned.
- **Inventory Module Development (November 21, 2026):** Inventory owns item masters, pricing and stock effects; Orders consumes current-branch references.
- **Dashboard, Branches and cross-branch policy discussions (November 21, 2026):** POS is strictly one authorized branch; another branch's operations are excluded.
- **Customer, Employee, Suppliers, Purchase, Administration, Reports, Returns, Cash, Assets & Maintenance, Expenses and Credit & Dues module discussions (November 20–21, 2026):** Owner boundaries and planned shared workflows were reviewed where project history was available. Full verbatim transcript links were not independently verified and therefore are not fabricated.
- **Native runtime/build tests and external API/admin behavior:** Not executed or changed during this documentation work; any production-readiness inference is **Needs Verification**.

## G. Coverage and Documentation-Only Change Boundary

- **Existing submodules:** 7
- **Functional table rows:** 31 (12 Implemented, 12 Proposed, 7 Future)
- **Unique canonical function keys across the seven tables:** 31; shared keys deliberately occur in more than one consumer table without minting duplicate owner keys.
- **Cross-module dependency matrix rows:** 28
- **Open decisions and verification items:** 17
- **Documentation boundary:** Only `lib/features/orders/Functional Expectation.md` is authorized for create/update/commit/push. No Dart, SQLite, hosting/API/admin configuration, folder structure or feature catalog change is part of this document.
