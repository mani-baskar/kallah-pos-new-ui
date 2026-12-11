# KALLAH POS — Cash Handling Module Functional Expectation

**Repository:** [mani-baskar/App_Kallah_POS](https://github.com/mani-baskar/App_Kallah_POS), branch `v1.0.1`  
**Output file:** `lib/features/cash/Functional Expectation.md`  
**Document type:** Functional expectation only; no approval to modify code, folders, configuration, schemas, API, or hosting.  
**Evidence baseline:** Reviewed target branch on November 21, 2026; branch state at document preparation was `d0233d975234b6131a8f4fa8650f80ed1b6e4d0e`.

## A. Module Overview

**Module name:** Cash Handling. **Existing module ID/folder:** `cash` / `lib/features/cash/`. **Purpose:** Establish complete accountability for physical money received, held, counted, handed over, transferred, deposited and disbursed by the activated branch. A cash movement is not itself a sale, purchase, expense, salary calculation, customer receivable allocation or return entitlement.

**Total submodules: 7 (Proposed); implemented Cash-specific submodules: 0.** The repository's Cash folder exists but contains only `.gitkeep`; no Cash page, Cash service or Cash-specific function permissions were verified. The seven submodule names below follow this conversation's Cash Handling scope. The older broader Cash & Payment Management discussion proposed ten sections, including digital settlement; those are historical reference, not approval to add tabs or code.

| # | Submodule | Proposed `module.submodule` visibility key | Verified Cash-specific implementation |
| --- | --- | --- | --- |
| 1 | Overview | `cash.overview` | None; Proposed or Future |
| 2 | Cash Register | `cash.register` | None; Proposed or Future |
| 3 | Cash In / Out | `cash.payments` | None; Proposed or Future |
| 4 | Shift & Handover | `cash.shifts` | None; Proposed or Future |
| 5 | Cash Reconciliation | `cash.reconciliation` | None; Proposed or Future |
| 6 | Cash Transfer & Deposit | `cash.transfers` | None; Proposed or Future |
| 7 | Reports & Audit | `cash.audit` | None; Proposed or Future |

**Existing shared / adjacent implementation verified:** `lib/core/database/Data Inject/Modules/Cash Handling.json` identifies enabled seed/preview module `cash`; `AppDataProvider.read('modules')` reads activated local `app_modules` when available, and `read('features')` exposes local feature snapshots; `AppDatabase` manages the encrypted local database and verified branch/device roster; `SystemSync` distributes system configuration while offline failures do not block billing. `SalesService` implements locally posted invoices and source-linked CASH `CONFIRMED` payment events, with UPI/CARD/BANK marked `PENDING`; `SalesPaymentsPage` provides collection UI. **These shared/external capabilities do not constitute implemented Cash pages, register counts, bank settlement, approval policies or Cash feature-level enforcement.**

### Status and namespace rules

- **Implemented:** exact capability was located in existing Dart code; any Implemented consumer item is still owned by its external module, not Cash.
- **Proposed:** agreed or necessary Cash workflow with no verified end-to-end Cash implementation or activation/permission wiring.
- **Future:** advanced function requiring a separate implementation decision, service contract, verified external evidence or shared integration.
- **Needs Verification:** uncertainty about an external reference, policy, key catalog or approval; not a fourth function-table status.
- The `cash` module ID is verified. The seven `cash.*` submodule keys and function keys are **proposed policy identifiers**, not evidence that current locally synchronized `app_features` already contains them. `cash.payments` is deliberately the **Cash In / Out** submodule's policy namespace because existing Sales, Credit, Purchase and Suppliers documents already cite `cash.payments.record_sale_collection` and `cash.payments.make_supplier_payment`. It is **not** an eighth Payments tab. The prior `cash.overview.current_shift_status` reference in Branches is preserved.
- Historical peer specifications sometimes label a logical `Cash Handling / Payments` owner. In this document that logical owner is reconciled as **Cash Handling / Cash In / Out** (policy namespace `cash.payments`); do not generate consumer-specific aliases for it. Final feature-catalog approval remains pending.

### Global visibility, authorization, custody and architecture contract

1. **Module visibility:** Activated local SQLite `app_modules` configuration for module `cash` is authoritative: `0` hides the module (drawer, shortcuts, routes and actions); `1` merely allows lower-level checks. Bundled JSON is seed/preview metadata, not the effective activated authority.
2. **Submodule visibility:** `cash.<submodule> = 0` hides/disables its tab, dashboard cards, direct navigation, quick actions and other entry points. `1` never overrides a denied function key or role/plan restriction.
3. **Function visibility:** Each `cash.<submodule>.<function>` key controls **all** buttons, menus, options, charts, actions and entry points for that same business function across every consumer. A `0` blocks both UI and direct/service invocation; `1` still requires actor, role, plan, device, tenant, active branch and business-state checks. Missing or unverified grants fail closed; display appropriate access-restriction/upgrade guidance.
4. **One canonical owner:** A consumer renders or calls the owner function using the **same canonical key**, not `sales.*` / `expenses.*` / `returns.*` duplicates. Sales owns invoice issue and its existing confirmed sale-linked collection source; Cash's future `cash.payments.record_sale_collection` consumes that source to update till custody **once**, not collect a second payment. Credit owns receivable/payable balances and allocations, Returns owns refund eligibility and approval, Employees owns payroll and attendance, Expenses owns expense recognition, Purchase owns supplier invoice, Suppliers owns supplier identity, and Reports owns long-period analytics.
5. **Local offline-first:** All operational reads, calculations, custody actions, approvals, exceptions and writes use the shared local encrypted SQLite and succeed without live hosting. Hosting may provide backup, synchronization/relay and centrally managed configuration distribution only; it must never be a live operational processing dependency. Never create a separate Cash database or independent local store.
6. **Strict single-branch scope:** Resolve the activated, authorized `branch_id` and tenant/device binding from local identity before every Cash view, report, lookup, movement, approval, export, reference and sync item. **Never** display, join, import or replicate another branch's sales, cash, stock, staff, payments or financial operations; no cross-branch filter or overview. Exceptional inter-branch physical-cash transfer needs a separately approved addressed handoff contract (Future Integration) and must not become multi-branch reporting.
7. **Physical versus digital money:** The register contains **only physical cash**. A pending UPI/card/bank claim, bank deposit intention, supplier collection-person claim, or customer promise is **not** confirmed cash or bank settlement. An accepted cash receipt changes drawer custody once; transferring that same cash from drawer to safe must not count as new income or expense.
8. **Lifecycle and integrity:** Prevent duplicate/negative/over-amount movements, double taps, overlapping custodians, closed-session posting, approval bypass and sync replay. Keep source IDs, register/session/custodian identity, time, reason and immutable audit history. Correct posted events through approved compensating actions, not destructive edits.
9. **Reuse-first boundary:** A future implementation must reuse `AppDataProvider`, `AppDatabase`, existing `SalesService` collection events, approved shared navigation/permissions, common UI and shared sync. No new file or folder is authorized by this expectation document.
10. **Sensitive money and people:** Show only what the current role/plan may access; mask amounts where required, protect cashier identity, require approvals for high-risk adjustments and retain accountability independently of staff attendance.
11. **No schema design here:** This document intentionally excludes SQLite/hosting table assumptions, column design, SQL, CREATE/ALTER statements, migration plans and API implementation contracts. Those belong to a separate approved planning phase.

## B. Submodule Functional Tables

### 1. Overview

**Purpose:** Present a controlled, current-branch operational picture of physical cash custody without re-calculating invoice revenue, credit balances or full historical analytics.  
**Display items:** Opening cash, confirmed cash received, confirmed cash paid out, expected cash, counted cash, variance, drawer/shift status, pending approvals, recent cash movement and alerts.  
**Submodule visibility key:** `cash.overview` (Proposed). A `0` must hide/disable this section and every related entry point; a `1` still requires each canonical function's individual permission and underlying role, plan and branch checks.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Cash overview workspace, opening float, last physical count & recent activity | Intention: Present the active branch's physical cash custody snapshot with financial privacy masking. Covers opening the overview, displaying signed-off opening float, latest accepted physical denomination count with timestamp, and recent source-linked cash movements. | `cash.overview.open` | Cash Handling / Overview | Dashboard; Branches; Cash Register; Reconciliation; Sales; Expenses; Returns & Refunds | Authorized active branch and register/session summaries -> read-only cash cards. | Proposed |
| Confirmed physical cash-in & cash-out totals | Intention: Summarize verified physical money entering and leaving branch custody. Covers aggregating source-linked confirmed CASH receipts (excluding pending UPI/card claims) and physically disbursed cash outflows (distinct from unpaid accrued expenses). | `cash.overview.cash_in_summary` | Cash Handling / Overview | Sales; Credit & Dues; Reports; Expenses; Returns & Refunds; Purchase | Source-linked confirmed CASH movements -> cash-in total; pending UPI excluded. | Proposed |
| Expected cash balance | Intention: Show locally derived opening float plus accepted cash in minus accepted cash out and custody transfers, without double counting Covers: Opening count + committed physical movements -> expected custody balance. | `cash.overview.expected_balance` | Cash Handling / Overview | Reconciliation; Dashboard | Opening count + committed physical movements -> expected custody balance. | Proposed |
| Cash shortage or excess | Intention: Show expected versus counted difference with status, not an automatic write-off Covers: Expected and counted amounts -> short/excess indicator; approvals remain separate. | `cash.overview.variance_summary` | Cash Handling / Overview | Reconciliation; Reports | Expected and counted amounts -> short/excess indicator; approvals remain separate. | Proposed |
| Current cash shift status | Intention: Show the register's open, counting, handover or closed state as an owner-gated summary Covers: Local current-branch cash session -> read-only shift state. | `cash.overview.current_shift_status` | Cash Handling / Overview | Branches / Branch Performance; Employees; Dashboard | Local current-branch cash session -> read-only shift state. | Proposed |
| Pending cash approvals & multi-drawer branch summary | Intention: Highlight cash exceptions awaiting review and summarize balances across multiple branch drawers. Covers queuing pending payout/variance/reopen approvals for authorized reviewers and grouping cash totals by authorized register within the active branch. | `cash.overview.pending_approvals` | Cash Handling / Overview | Administration; Cash Register; Reports | Local pending approval requests -> filtered queue; no automatic approval. | Proposed |
| Drawer cash threshold warning | Intention: Warn when expected or confirmed cash in a drawer crosses a configured limit. Covers: warning does not move cash (Locally approved drawer threshold + expected cash -> action alert). | `cash.overview.cash_limit_alert` | Cash Handling / Overview | Cash Register; Administration | Locally approved drawer threshold + expected cash -> action alert. | Proposed |

### 2. Cash Register

**Purpose:** Control the physical till/drawer lifecycle, opening float, cashier accountability and one active custodian at a time.  
**Display items:** Register name, cashier, opening amount, denomination check, current shift, custody location, expected balance, opening/closing history, drawer warnings and lock state.  
**Submodule visibility key:** `cash.register` (Proposed). A `0` must hide/disable this section and every related entry point; a `1` still requires each canonical function's individual permission and underlying role, plan and branch checks.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Cash register workspace, drawer list, availability status & expected cash | Intention: View and select logical cash drawers/tills for the active branch. Covers listing branch-scoped registers, displaying distinct lifecycle states (open, suspended, counting, handover, closed), and reading the canonical expected drawer cash balance. | `cash.register.open` | Cash Handling / Cash Register | Cash Overview; Employees; Administration; Sales; Branches; Overview; Reconciliation | Current branch register/session state -> drawer list and controls. | Proposed |
| Assign drawer custodian & prevent concurrent custody | Intention: Enforce single-cashier accountability per active drawer session. Covers assigning an eligible current-branch employee to a register session and rejecting overlapping or ambiguous concurrent custodian claims. | `cash.register.assign_cashier` | Cash Handling / Cash Register | Employees / Staff Directory; Shift & Handover; Employees; Administration | Employees' branch-authorized roster -> cash custody assignment. | Proposed |
| Open drawer session & record signed-off opening float | Intention: Start an attributable physical till session with verified starting cash. Covers validating role and prior session closure, capturing the counted opening float (with optional denomination breakdown), and activating the local drawer session. | `cash.register.open_register` | Cash Handling / Cash Register | Sales / New Billing; Shift & Handover; Cash Reconciliation; Cash Overview | Authorized cashier + register + opening float -> locally active session. | Proposed |
| Suspend or close drawer session & view register lifecycle history | Intention: Control temporary till suspension, verified session closure, and drawer lifecycle audit. Covers suspending new movements with a reason, requiring completed reconciliation/handover before closing a session, and viewing opening/custody/closure history. | `cash.register.close_register` | Cash Handling / Cash Register | Sales; Shift & Handover; Reconciliation; Reports & Audit; Administration | Completed count + variance decision -> state closure. | Proposed |
| Multi-drawer configuration & physical drawer hardware pulse | Intention: Support multiple concurrent branch tills and receipt-printer cash drawer kick integration. Covers configuring distinct branch drawer identities/custodians and triggering hardware open pulses with local audit logging. | `cash.register.multiple_drawers` | Cash Handling / Cash Register | Cash Overview; Employees; Administration / Business Settings | Future drawer configuration + concurrent session policy -> drawer-specific custody. | Future |

### 3. Cash In / Out

**Purpose:** Maintain the auditable custody-movement interface for money actually received or paid, with source-linked integrations. Preserve the existing provisional `cash.payments` namespace cited by other module specifications.  
**Display items:** Cash In, Cash Out, amount, cash source/destination, reason, cashier, linked invoice/refund/expense/payroll/supplier payment, evidence, approval, verification state and movement history.  
**Submodule visibility key:** `cash.payments` (Proposed). A `0` must hide/disable this section and every related entry point; a `1` still requires each canonical function's individual permission and underlying role, plan and branch checks.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Cash movement workspace, availability guard, idempotency & noncash separation | Intention: Govern all physical cash inflows and outflows with strict custody integrity. Covers opening the Cash In/Out workspace, requiring reason/actor/evidence, blocking unsupported negative-drawer payouts, enforcing source-linked idempotency, and excluding pending UPI/card claims from physical cash. | `cash.payments.open` | Cash Handling / Cash In / Out | Overview; Reports & Audit; Administration; Cash Register; Reconciliation; Sales; Returns & Refunds; Expenses; Credit & Dues; Sales / Payments & Credit | Active branch register and verified source references -> movement form and list. | Proposed |
| Manual cash top-up, cash removal & owner withdrawal | Intention: Record non-sale physical cash additions, authorized removals, and owner drawings. Covers capturing justified float top-ups, approved manual cash removals, and owner drawings distinctly from operating expenses or sales revenue. | `cash.payments.manual_cash_in` | Cash Handling / Cash In / Out | Cash Register; Overview; Administration; Reports | Validated external/personal cash source + count -> register movement and audit. | Proposed |
| Petty cash withdrawal | Intention: Link petty cash disbursement to the Expense owner's business reason without duplicating the expense document Covers: Approved expense or cash-advance reference -> physical payout; Expenses owns classification. | `cash.payments.petty_cash_payout` | Cash Handling / Cash In / Out | Expenses; Reports & Audit | Approved expense or cash-advance reference -> physical payout; Expenses owns classification. | Proposed |
| Sale cash collection custody bridge | Intention: Recognize already-confirmed Sales cash receipts in the assigned drawer exactly once. Covers: never re-run SalesService.collect or create a second sale payment (`sales.payments.record_cash_collection` confirmed source -> one Cash register movement/ref; idempotent replay). | `cash.payments.record_sale_collection` | Cash Handling / Cash In / Out | Sales / Payments & Credit; Dashboard | `sales.payments.record_cash_collection` confirmed source -> one Cash register movement/ref; idempotent replay. | Future |
| Supplier cash disbursement | Intention: Disburse approved supplier payments with evidence. Covers: Credit owns the payable allocation and Purchase owns supplier invoices (Supplier payable/source reference -> authorized physical payout -> single Credit allocation handoff). | `cash.payments.make_supplier_payment` | Cash Handling / Cash In / Out | Purchase / Purchase Invoices; Suppliers / Supplier Credit & Ledger; Credit & Dues | Supplier payable/source reference -> authorized physical payout -> single Credit allocation handoff. | Future |
| Expense cash payment | Intention: Record a real expense payout only after Expenses provides an approved, source-referenced payment intent Covers: Expenses-approved document -> cash-out; expense recognition remains in Expenses. | `cash.payments.record_expense_cash_payment` | Cash Handling / Cash In / Out | Expenses; Reports & Audit | Expenses-approved document -> cash-out; expense recognition remains in Expenses. | Future |
| Payroll cash payout | Intention: Record cash salary/advance disbursement against finalized Employees payroll evidence. Covers: never calculate payroll here (Approved payroll obligation -> cash movement; Employees owns payslip and deductions). | `cash.payments.record_salary_cash_payment` | Cash Handling / Cash In / Out | Employees / Salary & Payroll; Expenses | Approved payroll obligation -> cash movement; Employees owns payslip and deductions. | Future |
| Cash refund payout | Intention: Deduct physically returned cash only from an authorized Returns-owned refund case and never refund twice Covers: `returns.refunds.process_refund` result + approved tender -> one outgoing custody event. | `cash.payments.record_refund_cash_payout` | Cash Handling / Cash In / Out | Returns & Refunds / Refund Management; Sales | `returns.refunds.process_refund` result + approved tender -> one outgoing custody event. | Future |
| Customer advance cash receipt & compensating movement correction | Intention: Handle unapplied customer cash deposits and auditable error reversals. Covers recording received customer advance cash (for later Credit allocation) and requesting approved compensating entries for erroneous movements without deleting history. | `cash.payments.record_customer_advance` | Cash Handling / Cash In / Out | Customers; Credit & Dues; Sales; Reconciliation; Reports & Audit | Verified received cash -> unapplied receipt source; Credit owns later allocation. | Future |

### 4. Shift & Handover

**Purpose:** Track cashier-to-cashier/manager physical-cash custody, independently of Employees attendance or payroll shift calculation.  
**Display items:** Assigned cashier, shift start/end, register, expected and counted cash, handover amount, giver/receiver acknowledgements, discrepancies, outstanding approvals and finalized state.  
**Submodule visibility key:** `cash.shifts` (Proposed). A `0` must hide/disable this section and every related entry point; a `1` still requires each canonical function's individual permission and underlying role, plan and branch checks.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Cash shift lifecycle & cashier-to-register custody roster | Intention: Manage cashier drawer-custody shifts independently of HR time-attendance punches. Covers viewing active branch drawer assignments, starting a signed-off cashier till shift, and initiating shift end/counting transition. | `cash.shifts.open` | Cash Handling / Shift & Handover | Employees; Overview; Cash Register; Reconciliation; Employees / Attendance & Shifts; Administration | Active cash sessions + authorized staff -> shift panel. | Proposed |
| Shift handover preparation, physical count, dual acceptance & discrepancy resolution | Intention: Transfer physical drawer custody safely between outgoing and incoming cashiers/managers. Covers freezing the movement window, capturing outgoing denomination counts, requiring explicit receiver acceptance, and routing count mismatches to discrepancy review. | `cash.shifts.handover_receiver_acceptance` | Cash Handling / Shift & Handover | Cash Register; Reconciliation; Reports & Audit; Employees; Administration | Giver evidence + receiver verification -> accepted custody transition. | Proposed |
| Unclosed shift alerts, post-close movement block & handover history | Intention: Enforce shift closure boundaries and preserve custody handover history. Covers alerting on unclosed drawer shifts, blocking ordinary cash postings against closed sessions, and displaying chronological handover and variance decisions. | `cash.shifts.shift_handover_history` | Cash Handling / Shift & Handover | Overview; Branches; Sales; Expenses; Returns & Refunds; Reports & Audit; Employees | Current branch custody events -> read-only history. | Proposed |
| Emergency cashier reassignment & offline handover conflict resolution | Intention: Recover drawer custody safely during staff absence or multi-device sync conflicts. Covers manager-supervised emergency shift reassignment and audited resolution of competing offline handover events. | `cash.shifts.emergency_reassignment` | Cash Handling / Shift & Handover | Administration / Access & Security; System Sync; Administration | Incomplete shift + manager validation -> supervised custody recovery. | Future |

### 5. Cash Reconciliation

**Purpose:** Compare real physical cash against expected custody, document discrepancies and control close-out independently of sales posting.  
**Display items:** Denomination grid (₹500, ₹200, ₹100, ₹50, ₹20, ₹10 and locally applicable notes/coins), expected cash, actual count, shortage/excess, blind count status, reviewer, reason, approval and close-out evidence.  
**Submodule visibility key:** `cash.reconciliation` (Proposed). A `0` must hide/disable this section and every related entry point; a `1` still requires each canonical function's individual permission and underlying role, plan and branch checks.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Reconciliation workspace, denomination grid, cut-off expectation & count confirmation | Intention: Execute physical note/coin counting and compare against expected drawer custody at cut-off. Covers opening eligible sessions, entering denomination counts (₹500–₹10 and coins), computing reproducible cut-off expected cash, and sealing the cashier's physical count. | `cash.reconciliation.open` | Cash Handling / Cash Reconciliation | Cash Register; Shift & Handover; Reports & Audit; Overview | Local open sessions -> reconciliation workflow. | Proposed |
| Blind cash closing | Intention: Optionally conceal expected balance from the counting cashier until a committed count is submitted Covers: Authorized policy -> masked expectation -> sealed count. | `cash.reconciliation.blind_cash_closing` | Cash Handling / Cash Reconciliation | Cash Register; Administration | Authorized policy -> masked expectation -> sealed count. | Proposed |
| Shortage/excess detection, reason capture, recount request & manager approval | Intention: Investigate and authorize physical cash variances without automatic write-offs. Covers computing actual-minus-expected shortage/excess, requiring explanation reasons, requesting a sealed recount, queuing exceptions, and enforcing Manager/Owner approval. | `cash.reconciliation.variance_approval` | Cash Handling / Cash Reconciliation | Overview; Reports & Audit; Administration; Administration / Access & Security; Cash Register; Shift & Handover | Pending variance + policy/role -> decision and audit. | Proposed |
| Seal reconciliation, end-of-day till close, replay guard & post-close adjustment | Intention: Finalize daily branch till closure and protect sealed counts from tampering or replay. Covers locking approved session reconciliations, confirming end-of-day drawer closure, blocking duplicate sync replays, and routing post-close errors through compensating adjustments. | `cash.reconciliation.end_of_day_cash_close` | Cash Handling / Cash Reconciliation | Cash Register; Shift & Handover; Overview; Reports & Audit; Administration; System Sync | Current branch register closure states -> local daily cash close status. | Proposed |

### 6. Cash Transfer & Deposit

**Purpose:** Track intra-branch physical cash custody between drawer, manager, safe and bank deposit stages while separating intended deposits from confirmed deposits.  
**Display items:** Source location, destination location, transfer amount, handover parties, reason, vault/safe balance, bank/deposit reference, submitted/confirmed states, receipt evidence and exceptions.  
**Submodule visibility key:** `cash.transfers` (Proposed). A `0` must hide/disable this section and every related entry point; a `1` still requires each canonical function's individual permission and underlying role, plan and branch checks.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Intra-branch custody transfers (drawer, manager, safe) & safe balance view | Intention: Track internal physical cash movements between registers, managers, and the branch safe without creating fake income or expense. Covers cashier-to-manager pickups, manager-to-safe drops, safe-to-drawer float replenishment, and safe balance visibility. | `cash.transfers.drawer_to_manager` | Cash Handling / Cash Transfer & Deposit | Cash Register; Overview; Shift & Handover; Reports & Audit; Reconciliation | Drawer custody -> manager custody; one paired transfer. | Proposed |
| Two-party custody acceptance & threshold transfer approval | Intention: Prevent unilateral internal cash movement claims. Covers requiring both sender and receiver acknowledgement before custody transfers complete and enforcing Manager/Owner approval for high-value transfers. | `cash.transfers.transfer_approval` | Cash Handling / Cash Transfer & Deposit | Administration; Reports & Audit; Shift & Handover; Cash Register | Transfer request + local role/policy -> decision. | Proposed |
| Bank deposit preparation, slip confirmation & status timeline | Intention: Track physical cash prepared and handed over for bank deposit while keeping bank clearing distinct. Covers reserving safe/manager cash for deposit, recording physical bank handover slip evidence, and displaying the prepared/in-transit/submitted deposit timeline. | `cash.transfers.bank_deposit_request` | Cash Handling / Cash Transfer & Deposit | Overview; Reports & Audit; Administration | Safe/manager custody + deposit intent -> pending deposit reference. | Proposed |
| Bank-cleared settlement verification & deposit discrepancy investigation | Intention: Verify final bank settlement and handle rejected or short deposits safely. Covers marking deposits bank-cleared only from authorized bank evidence and routing short/missing/rejected deposits to supervised exception investigation. | `cash.transfers.bank_settlement_verification` | Cash Handling / Cash Transfer & Deposit | Reports & Analytics; Administration; Reconciliation | Future bank statement or verified provider evidence -> confirmed settlement. | Future |
| Exceptional inter-branch cash handoff | Intention: Represent a separately approved physical cash handoff only through an addressed, authorized transfer contract. Covers: no viewing or importing another branch's operations (Future minimal transfer envelope -> authorized destination acknowledgement; no foreign branch financial data). | `cash.transfers.interbranch_cash_handoff` | Cash Handling / Cash Transfer & Deposit | Branches; Future Integration | Future minimal transfer envelope -> authorized destination acknowledgement; no foreign branch financial data. | Future |

### 7. Reports & Audit

**Purpose:** Provide transaction-level accountability, cash book and operational exception review; leave broad historical trend analytics, profitability and enterprise reporting to Reports & Analytics.  
**Display items:** Daily cash book, drawer/cashier movement list, daily custody opening/closing, shortages, overages, deposit chain, approval changes, actor, timestamps, source references, filters and authorized exports.  
**Submodule visibility key:** `cash.audit` (Proposed). A `0` must hide/disable this section and every related entry point; a `1` still requires each canonical function's individual permission and underlying role, plan and branch checks.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Cash audit workspace, daily cash book & filterable movement log | Intention: Provide transaction-level physical cash book accountability for the active branch. Covers viewing daily opening/in/out/transfer/closing balances, searching immutable movement history, and filtering by session, cashier, register, type, and date. | `cash.audit.daily_cash_book` | Cash Handling / Reports & Audit | Administration; Reports & Analytics; Dashboard; Sales; Expenses; Purchase; Returns & Refunds; Cash Register | Local source-linked cash movements -> date-specific cash book. | Proposed |
| Cashier accountability statement, variance log & approval audit trail | Intention: Audit cashier responsibility, drawer variances, and sensitive payout approvals. Covers per-cashier session statements, shortage/excess approval history, drawer custody timelines, and chronological reviewer decision logs. | `cash.audit.cashier_statement` | Cash Handling / Reports & Audit | Employees; Administration; Reconciliation; Reports & Analytics; Cash Register | Shift custody + movements + counts -> cashier statement. | Proposed |
| Originating document drill-down, integrity checks & append-only retention | Intention: Trace every cash movement to its originating business document and verify ledger integrity. Covers navigating to owner invoices/expenses/refunds/payslips, flagging missing source refs or mismatched handoffs, and preserving immutable compensating trails. | `cash.audit.source_link_navigation` | Cash Handling / Reports & Audit | Sales; Expenses; Returns & Refunds; Purchase; Employees; Reconciliation; System Sync; Administration; Reports & Analytics | Cash source reference -> owner-gated detail screen. | Proposed |
| Privacy-masked cash view, controlled cash-book export & Reports handoff | Intention: Protect sensitive cash figures and hand off audited facts to Reports & Analytics. Covers applying financial privacy masking/relock, generating access-controlled current-branch cash book exports, and supplying audited cash facts to Reports. | `cash.audit.report_handoff` | Cash Handling / Reports & Audit | Administration; Reports & Analytics; Dashboard | Cash-owned local report facts -> Reports-owned analytical presentation. | Future |

### Cross-owned functions displayed or invoked by Cash Handling

The following are **not new Cash-owned functions**, and they retain the owner-module keys already present in related documents. They are external references, not additional Cash submodules. Their status describes the identified owner capability, not a working Cash integration.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Sales cash receipt source | Intention: Reuse the existing verified posted-sale cash collection source rather than creating a second sale payment Covers: `SalesService.collect` / sale posting -> confirmed Sales payment -> future Cash custody bridge. | `sales.payments.record_cash_collection` | Sales & Billing / Payments & Credit | Cash In / Out; Overview; Reconciliation | `SalesService.collect` / sale posting -> confirmed Sales payment -> future Cash custody bridge. | Implemented |
| Noncash sale claim source | Intention: Display unverified UPI/card/bank intent distinctly from cash, following existing Sales semantics Covers: Existing Sales pending claim -> pending noncash presentation; no cash movement. | `sales.payments.record_pending_non_cash` | Sales & Billing / Payments & Credit | Cash In / Out; Overview | Existing Sales pending claim -> pending noncash presentation; no cash movement. | Implemented |
| Verify external payment | Intention: Reuse Sales' owner-approved verification contract before an external sale claim is counted as confirmed payment Covers: Approved future evidence -> confirmed source; not automatically drawer cash. | `sales.payments.verify_external_payment` | Sales & Billing / Payments & Credit | Cash In / Out; Credit & Dues | Approved future evidence -> confirmed source; not automatically drawer cash. | Future |
| Customer payment allocation | Intention: Display Credit's allocation status. Covers: Cash supplies receipt evidence but cannot independently settle dues (Verified receipt -> Credit allocation exactly once). | `credit.collections.allocate_customer_payment` | Credit & Dues / Collections & Payments | Cash In / Out; Customers; Reports | Verified receipt -> Credit allocation exactly once. | Proposed |
| Customer advance allocation | Intention: Route a verified advance to Credit for later invoice allocation Covers: Cash receipt evidence -> future Credit allocation, not a new sale. | `credit.collections.allocate_customer_advance` | Credit & Dues / Collections & Payments | Cash In / Out; Customers | Cash receipt evidence -> future Credit allocation, not a new sale. | Future |
| Supplier payment allocation | Intention: Consume Credit's single accepted supplier-payable allocation after Cash confirms disbursement Covers: Confirmed cash payout -> Credit allocation once. | `credit.settlements.allocate_supplier_payment` | Credit & Dues / Adjustments & Recovery | Cash In / Out; Purchase; Suppliers | Confirmed cash payout -> Credit allocation once. | Future |
| Refund approval and processing | Intention: Use the Returns-owned refund lifecycle to authorize payment. Covers: Cash only controls physical payout (Approved return entitlement -> refund execution -> cash movement evidence). | `returns.refunds.process_refund` | Returns & Refunds / Refund Management | Cash In / Out; Reconciliation | Approved return entitlement -> refund execution -> cash movement evidence. | Proposed |
| Original permitted payment methods | Intention: Read the branch's permitted tender methods without copying its branch-configuration function Covers: Local authorized payment-method policy -> display/validation. | `branches.branch_configuration.allowed_payment_methods` | Branches / Branch Configuration | Cash In / Out; Sales | Local authorized payment-method policy -> display/validation. | Proposed |
| Sensitive finance masking | Intention: Reuse Dashboard's privacy gating rather than creating a competing privacy-unlock contract Covers: Shared privacy/unlock state -> masked monetary widgets. | `dashboard.overview.financial_privacy_guard` | Dashboard / Overview | Overview; Reports & Audit | Shared privacy/unlock state -> masked monetary widgets. | Future |

## C. Cross-Module Dependency Matrix

The matrix documents unique owner-to-consumer interaction contracts, **not** new module keys. A listed `cash.*` key always keeps its one Cash owner, even where displayed elsewhere.

| Canonical Function Key | Function Owner | Consumers | Expected Interaction |
| --- | --- | --- | --- |
| `cash.overview.current_shift_status` | Cash / Overview | Branches / Branch Performance; Dashboard | Current-branch drawer status only; no closing from consumer. |
| `cash.overview.expected_balance` | Cash / Overview | Dashboard; Reconciliation | Physical expected cash figure; not invoiced revenue or bank balance. |
| `cash.overview.cash_in_summary` | Cash / Overview | Dashboard; Reports | Confirmed physical cash in, excluding pending digital payments. Physical payouts only; not all Expense records. |
| `cash.overview.variance_summary` | Cash / Overview | Dashboard; Administration | Read-only shortage/excess indicator and review state. |
| `cash.register.assign_cashier` | Cash / Cash Register | Employees; Administration | Consume authorized staff roster; do not edit employment/attendance. |
| `cash.register.open_register` | Cash / Cash Register | Sales; Employees | Open a controlled drawer session before cash custody actions. |
| `cash.register.close_register` | Cash / Cash Register | Shift & Handover; Reconciliation | Requires sealed count and approvals; do not rewrite Sales. |
| `cash.payments.record_sale_collection` | Cash / Cash In / Out | Sales / Payments & Credit; Reports | Once-only Cash custody projection from already-confirmed Sales receipt. |
| `sales.payments.record_cash_collection` | Sales / Payments & Credit | Cash In / Out; Credit & Dues | Existing Sales source; do not collect again in Cash. |
| `sales.payments.record_pending_non_cash` | Sales / Payments & Credit | Cash In / Out; Credit & Dues | Keep pending external tender outside physical drawer. |
| `sales.payments.verify_external_payment` | Sales / Payments & Credit | Cash In / Out; Credit & Dues | Future confirmation evidence; does not itself imply bank clearing. |
| `cash.payments.make_supplier_payment` | Cash / Cash In / Out | Purchase; Suppliers; Credit & Dues | Payout evidence after authorized supplier payment; Credit allocates due. |
| `credit.settlements.allocate_supplier_payment` | Credit & Dues / Adjustments & Recovery | Cash In / Out; Purchase; Suppliers | Credit consumes one confirmed supplier payout; no double allocation. |
| `credit.collections.allocate_customer_payment` | Credit & Dues / Collections & Payments | Cash In / Out; Customers; Sales | Credit allocates confirmed receipt to dues once. |
| `credit.collections.allocate_customer_advance` | Credit & Dues / Collections & Payments | Cash In / Out; Customers | Future advance allocation, no sale creation. |
| `cash.payments.record_refund_cash_payout` | Cash / Cash In / Out | Returns / Refund Management; Sales | Drawer payout only for approved Returns entitlement. |
| `returns.refunds.process_refund` | Returns / Refund Management | Cash In / Out; Customers | Authoritative refund case and duplicate-refund protection. |
| `cash.payments.record_expense_cash_payment` | Cash / Cash In / Out | Expenses; Reports | Physical payout linked to Expenses source, not expense recreation. |
| `cash.payments.record_salary_cash_payment` | Cash / Cash In / Out | Employees; Expenses | Physical cash salary disbursement, not payroll computation. |
| `cash.shifts.open` | Cash / Shift & Handover | Employees; Administration | Cash custody assignment distinct from attendance. |
| `cash.shifts.handover_receiver_acceptance` | Cash / Shift & Handover | Employees; Cash Register | Explicit two-sided custody acceptance. |
| `cash.reconciliation.variance_approval` | Cash / Cash Reconciliation | Administration; Reports | Manager/Owner exception decision with audit. |
| `cash.reconciliation.blind_cash_closing` | Cash / Cash Reconciliation | Cash Register; Administration | Mask expected count until cashier commits physical count. |
| `cash.transfers.drawer_to_manager` | Cash / Cash Transfer & Deposit | Cash Register; Reports; Reconciliation | Transfer custody without net income/outflow double counting. Safe receipt only after manager custody acceptance. |
| `cash.transfers.bank_deposit_request` | Cash / Cash Transfer & Deposit | Reports; Administration | Deposit intent is not bank-cleared funds. |
| `cash.transfers.bank_settlement_verification` | Cash / Cash Transfer & Deposit | Reports & Analytics | Future verified bank evidence; never trust manual reference alone. |
| `cash.transfers.interbranch_cash_handoff` | Cash / Cash Transfer & Deposit | Branches; Future Integration | Future addressed exception only, without other-branch operational access. |
| `cash.audit.daily_cash_book` | Cash / Reports & Audit | Reports & Analytics; Dashboard | Source-linked daily cash book; Reports owns long-period analytics. |
| `cash.audit.cashier_statement` | Cash / Reports & Audit | Employees; Administration | Cash accountability without duplicating payroll/attendance. |
| `cash.audit.source_link_navigation` | Cash / Reports & Audit | Sales; Purchase; Expenses; Returns; Employees | Owner-gated navigation to original business document. |
| `cash.audit.report_handoff` | Cash / Reports & Audit | Reports & Analytics | Provide current-branch local cash facts, not separate P&L analytics. |
| `branches.branch_configuration.allowed_payment_methods` | Branches / Branch Configuration | Cash In / Out; Sales | Read allowed tender choices; no payment posting. |
| `dashboard.overview.financial_privacy_guard` | Dashboard / Overview | Cash Overview; Reports & Audit | Reuse sensitive money masking/unlock policy. |

### Financial ownership and Future Integration boundaries

- **Sales & Billing:** Creates/holds/posts invoices and currently records sale-linked CASH collections via `SalesService`. Cash must not create or edit a Sales invoice, re-insert `fin_payments` for the same receipt or mark pending digital claims confirmed. A Cash drawer projection is future integrated and source-idempotent.
- **Credit & Dues, Customers and Suppliers:** Credit owns receivable/payable balances, allocation, ageing, due management and settlement; Customers and Suppliers own party records. Cash owns the receipt/payout's **physical custody** and evidence. An unallocated cash receipt is not an automatically closed due.
- **Purchase:** Owns purchase orders, receipts and supplier invoice lifecycle. A PO by itself does not book a payment; supplier payout only after a permitted obligation and Cash payment verification.
- **Returns & Refunds:** Owns return eligibility, refund entitlement, approval, refund method and refund processing. Cash consumes authorized payout outcome and handles drawer custody once. No second independent refund approval.
- **Expenses:** Owns expense classification and recognition. Cash owns real physical petty-cash/payout execution, so an unpaid expense is not cash out and a custody transfer is not an expense.
- **Employees:** Owns attendance shifts, roster, salary, advances, incentives and payroll. Cash shifts establish till accountability only. Cash payouts consume finalized obligations; they do not calculate salary.
- **Branches and Administration:** Branches supplies the current-branch identity/configuration and approved payment methods. Administration supplies plan, security, device and approval policy infrastructure. Neither module may view or transfer another branch's operational finances through this POS.
- **Dashboard and Reports & Analytics:** Dashboard provides compact active-branch KPIs; Cash owns granular operational cash book and reconciliation; Reports owns detailed multi-period analytics **within the same branch only**. Never show cross-branch or all-branches financial figures.
- **System Sync and future bank integrations:** Sync only approved local events/settings without duplicate financial effects. Digital-payment verification and bank-clearing require a separately approved trustworthy evidence mechanism; a customer screenshot, manual UPI reference or bank deposit slip is insufficient evidence of cleared funds by itself.
- **Physical cash branch transfer:** Suggested earlier, but **Future Integration only**, and only via explicitly authorized addressed custody handoff that does not expose foreign branch ledger data; not a permission to build multi-branch queries or UI.

## D. Functional and Security Acceptance Criteria (future implementation, not evidence of completion)

1. A `cash` module setting of `0` eliminates all Cash UI/shortcuts/routes and denies direct calls; `1` still enforces submodule and function toggles.
2. Each `cash.<submodule>` and `cash.<submodule>.<function>` setting of `0` hides or disables all manifestations, including embedded Sales/Branches/Dashboard actions; direct calls fail closed with a suitable permission/plan message.
3. Every read/write uses the device's activated tenant and authorized `branch_id`; attempts to pass any foreign branch ID, or include foreign records in an export/sync, are rejected.
4. Cash in/out, counting, handover and local settlement-state processing remain possible offline through the existing shared encrypted local database. No hosting query is needed to complete a Cash action.
5. A confirmed Sales CASH payment appears once in the Cash register after approved integration. Retrying the action or replaying a sync cannot create a second receipt or duplicate Credit allocation.
6. Pending UPI/card/bank claims never increase physical cash, and bank deposit request/submission is visibly different from verified bank settlement.
7. Internal drawer-to-manager-to-safe transfers update custody locations without changing the branch's total physical cash or duplicating income/expense.
8. Opening floats and actual closing counts require accountable actors, denomination/physical evidence as appropriate, and a clear cut-off timestamp. Expected cash is based on accepted physical movements rather than issued invoices alone.
9. Blind closing, when enabled, prevents the cashier from reading expected cash before submitting a sealed count; administrators may access it only under approved privacy and audit controls.
10. A nonzero variance requires an explanation and any configured authorization. Closing/reopening/compensating adjustments retain original evidence; sealed sessions are immutable in ordinary workflows.
11. Two cashiers cannot own one active drawer simultaneously. Every handover identifies outgoing and accepting custodians and distinguishes rejected transfers from accepted ones.
12. Purchases, Expenses, Payroll, Returns, Suppliers and Credit can display Cash-owned payment functions under the **same owner keys**; none creates a duplicate local financial posting or business document.
13. An owner withdrawal is not classified as a routine Expense without an approved accounting policy; salary cash payout does not change Employees payroll calculation.
14. Every transfer, payout, approval, variance and correction is traceable to its source, actor, reason, state, timestamp and original reference; correction preserves history.
15. Cash Overview, Cash Audit and any exported statements contain **only current-branch** records and never enable cross-branch comparisons, branch selection or another branch's staff/financial insights.
16. Future hardware integration, multi-register support, bank reconciliation or exceptional inter-branch cash movement is **not** treated as existing until separately approved and verified.
17. Implementations must reuse the project `.ai/` agent constraints, central SQLite/service/UI infrastructure and established existing owner functions. A new folder or code file needs its own explicit approval.
18. Before claiming implementation, verify per-feature gates, device activation, approved plan limits, offline outcomes, duplicate-source protection and focused Android/Windows compatibility checks. No runtime test or build is claimed for this documentation-only task.

## E. Open Decisions / Conflicts / Needs Verification

| ID | Item | Resolution or remaining verification |
| --- | --- | --- |
| NV-01 | Exact system feature registry | `cash` module ID is verified; seven proposed submodule/function keys are **not** proven present in centrally distributed `app_features`. Verify catalog/permissions before runtime implementation. |
| NV-02 | Cash vs broader historic Cash & Payment blueprint | This conversation establishes seven Cash Handling submodules; October broader ten-section proposal includes customer advances, digital payment verification and payment settings. Treat nonmatching sections as Future Integration, not extra tabs. |
| NV-03 | `cash.payments` namespace versus UI label | Preserve peer-document references `cash.payments.record_sale_collection` and `cash.payments.make_supplier_payment`; map to Cash In / Out. Final owner-signoff on policy namespace is pending. Do not register aliases. |
| NV-04 | Sale collection source versus Cash drawer projection | Sales currently creates confirmed CASH receipts. Cash must create only a source-linked custody projection, not duplicate Sales payment; exact shared-service contract is not implemented. |
| NV-05 | Credit ownership and feature module ID | Credit & Dues is documented in `lib/features/credit_dues/`, but independent `credit` module registration, activation and implementation are not verified. Cross-module `credit.*` keys remain Proposed/Future. |
| NV-06 | Cash register/session persistence | No verified Cash-specific UI/service exists. Opening/closing, till movement, safe custody, handover, bank deposit and approval behavior require a separately approved implementation plan; no data-model assumptions here. |
| NV-07 | Branch and functional access enforcement | Shared activated module/feature snapshots exist, but full Cash service-level function gates, plan/role-specific permissions, self-approval prevention and direct-invocation checks are unimplemented/unverified. |
| NV-08 | Expense, supplier and payroll source contracts | Expenses and Cash folders are placeholders; Purchase and Suppliers contracts exist but have no verified supplier payout engine. Salary/expense/supplier cash handoff evidence and ownership contracts require integration approval. |
| NV-09 | Refund money movement and return decision | Returns contract exists, but no approved Cash refund payout integration or confirmed refund processor was found. Duplicate payout/reversal policy requires owner alignment. |
| NV-10 | Blind close / denomination / variance policy | Supported denominations, optional blind counting, materiality thresholds, variance tolerance, reviewer roles, dual approvals and cash limit thresholds need business policy approval. |
| NV-11 | Bank evidence and deposit settlement | Deposit slip/manual reference alone cannot prove bank-cleared settlement. Provider evidence contract, exception states and cash-in-transit policy remain pending approval. |
| NV-12 | Exceptional branch-to-branch physical cash | Earlier outline mentions inter-branch cash transfers, but this POS is strictly single-branch scoped. Such handoff is future, requires explicit authorization and a minimal addressed envelope; foreign branch operations remain prohibited. |
| NV-13 | Dashboard privacy policy reuse | Privacy lock behavior is discussed but not independently verified as a complete Cash-compatible implementation; exact common policy key/timeout integration is Future. |
| NV-14 | Reporting and historical period ownership | Cash operational daily cash book vs Reports detailed analytics boundary is specified; `reports.*` finalized keys and exact export policy require owner-module verification. |
| NV-15 | Reconciliation timing and shared funds | Multi-drawer cash custody, safe acceptance, cut-off/time-zone behavior and offline conflicts across devices require a single approved business rule set. |
| NV-16 | Cross-module version drift | Peer documents can predate newer Credit/Sales/Returns changes and cite provisional Cash owners. Reconcile documented keys against the feature catalog before changing code or configuration. |
| NV-17 | Future business interface links | Physical drawer hardware, digital verification, bank clearing and inter-branch relay have no verified implemented shared interfaces or approved external integration in the target branch. |

## F. Source References and Verification Scope

### Verified project instructions, current branch and code (read-only)

- [AI development rules](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/AGENT_RULES.md) — branch-only scope, no unapproved file/folder changes, reuse first.
- [Project context](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/PROJECT_CONTEXT.md) — staged historical decisions; earlier status snapshots are not current implementation proof.
- [Cash module folder](https://github.com/mani-baskar/App_Kallah_POS/tree/v1.0.1/lib/features/cash) — existing `.gitkeep` only before this document.
- [Cash Handling JSON metadata](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/Data%20Inject/Modules/Cash%20Handling.json) — verified `id: cash`, bundled preview status.
- [Shared AppDataProvider](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/app_data_provider.dart) — local module, feature, business and UI resource access.
- [Local AppDatabase](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/app_database.dart) — activated branch/device and module/feature catalog infrastructure; schema not reproduced here.
- [SystemSync](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/system_sync/system_sync.dart) — centrally managed configuration distribution, with local-first error handling.
- [SalesService](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_service.dart) and [SalesPaymentsPage](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_payments_page.dart) — existing local sale payment events and UI.

### Related expectation documents inspected on `v1.0.1` (read-only)

- [Sales & Billing](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/Functional%20Expectation.md)
- [Credit & Dues](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/credit_dues/Functional%20Expectation.md)
- [Returns & Refunds](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/returns/Functional%20Expectation.md)
- [Purchase](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/purchase/Functional%20Expectation.md)
- [Suppliers](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/suppliers/Functional%20Expectation.md)
- [Customers](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/customers/Functional%20Expectation.md)
- [Employees](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/employees/Functional%20Expectation.md)
- [Branches](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/branches/Functional%20Expectation.md)
- [Inventory & Stock](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/Functional%20Expectation.md)
- [Orders & Tables](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/Functional%20Expectation.md)
- [Administration](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/Functional%20Expectation.md)

**Unavailable current expectation references:** No `Functional Expectation.md` was present in `lib/features/expenses/`, `lib/features/reports/`, `lib/features/assets/` or `lib/features/dashboard/` at inspection; Cash-specific document did not yet exist. These links and canonical keys are **Needs Verification**, not fabricated.
 
### Project conversation topics consulted

- **Current conversation:** Cash Handling module scope — Overview, Cash Register, Cash In / Out, Shift & Handover, Cash Reconciliation, Cash Transfer & Deposit, Reports & Audit; blind closing, cash thresholds, dual approval and cross-module nonduplicating payment handoffs.
- **Historical KALLAH POS Cash & Payment Management blueprint (October 22, 2026):** Payment Dashboard; Cash Drawer; Payment Collection; Customer Collections & Advances; Outgoing Payments; Shift/Cashier; Cash Reconciliation; UPI/Card/Digital; Payment History/Ledger/Audit; Settings/Security. This historical draft does not override the seven submodules of the current conversation.
- **Related November 21, 2026 module discussions:** Sales & Billing, Orders & Tables, Returns & Refunds, Inventory, Suppliers, Purchase, Credit & Dues, Customers, Employees, Branches, Dashboard, Reports & Analytics, Expenses and Administration shared policies. Direct per-conversation URLs were not independently verified, so none is invented.
- **Project-wide active-branch design decision:** Operational and financial POS data must remain exclusively within the device's verified current `branch_id`; a different future app, not this POS, would be used for multi-branch management.

### Documentation coverage and change boundary

- **Seven Cash submodules:** Overview; Cash Register; Cash In / Out; Shift & Handover; Cash Reconciliation; Cash Transfer & Deposit; Reports & Audit.
- **Cash-owned function rows:** 38; **externally owned function rows:** 9; **all detailed function rows:** 47; **unique documented function keys:** 47.
- **Cross-module dependency matrix interactions:** 33.
- **Explicit unresolved / Needs Verification items:** 17 (NV-01 to NV-17).
- **Status:** Cash-owned rows are Proposed or Future; no Cash-specific implementation or feature registry activation is claimed. Two externally owned existing Sales source functions are Implemented, as verified in Dart; other external functions are Proposed/Future.
- **Authorized repository change:** create/update this one `Functional Expectation.md` file in the existing Cash folder. No code, schema, metadata, other document, existing `.gitkeep`, folder structure or other repository may change.
