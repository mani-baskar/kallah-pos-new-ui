# KALLAH POS — Expenses Module Functional Expectation

**Repository:** `mani-baskar/App_Kallah_POS`  
**Branch:** `v1.0.1`  
**Target:** `lib/features/expenses/Functional Expectation.md`  
**Source snapshot inspected:** `53672fa8c1a1ece1e78d89d75d2f2eae91b6f52b` on 21 November 2026.  
**Scope:** Functional expectations and owner contracts only; does not approve implementation or change code, folders, feature registry, SQLite design, API or Admin.

## A. Module Overview

**Module name:** Expenses. **Verified module ID:** `expenses`. **Verified existing folder:** `lib/features/expenses/`.

**Purpose:** Manage all authorized, branch-local business operating expenses not owned by a different POS module, including capture, classification, recurring bills, service-bill evidence, staff reimbursements, approval controls and budgets. Use one canonical expense source when a cost is displayed in multiple modules.

**Short description:** Offline-first operational cost management with independent payment, payable, payroll, purchase, asset and reporting ownership. Recording an approved expense must not by itself move cash or settle a liability.

**Expected submodule count: 7. Implemented Expenses-specific submodules: 0.** The existing folder contains only `.gitkeep`; there is no Expenses Dart page/service. `Expenses.json` declares the module ID and navigation metadata. Existing generic navigation and local configuration support do **not** implement these business functions.

| Order | Submodule | Proposed visibility key | Dedicated implementation |
| --- | --- | --- | --- |
| 1 | Overview | `expenses.overview` | Not implemented |
| 2 | Expense Entry | `expenses.expense_entry` | Not implemented |
| 3 | Recurring Expenses | `expenses.recurring_expenses` | Not implemented |
| 4 | Bills & Due Tracking | `expenses.bills_due_tracking` | Not implemented |
| 5 | Staff Reimbursements | `expenses.staff_reimbursements` | Not implemented |
| 6 | Approvals & Controls | `expenses.approvals_controls` | Not implemented |
| 7 | Budget & Reports | `expenses.budget_reports` | Not implemented |

### Status, naming and configuration contract

- **Implemented** means verified running source behavior, not an intended mock-up. No Expenses-owned function in the tables below is marked Implemented.
- **Proposed** means the business behavior is defined, but no corresponding Expenses implementation has been verified.
- **Future** means new owner-service, dataset, approval policy or integration is required. Future Integration does not authorize any new file or implementation.
- Canonical format is `<owner_module>.<owner_submodule>.<snake_case_function>`; module key `expenses` is verified. All `expenses.*` submodule and function keys in this document are **proposed** unless separately proven in the effective synced feature catalog.
- The existing Branches documentation references `expenses.overview.branch_expense_summary`; it is deliberately reused verbatim. Folder names and feature namespaces must be reconciled with current hosting catalog rather than renamed for cosmetics.
- **Module visibility:** Activated local SQLite `app_modules` (user-facing modules config) uses `0` = Hide, `1` = Show. Bundled JSON may preview/seed only; it is not the post-activation authority.
- **Submodule and function visibility:** Local current-branch `app_features` (user-facing features config) controls keys such as `expenses.bills_due_tracking` and `expenses.bills_due_tracking.register_bill`. For value `0`, hide/disable **all** tabs, actions, buttons, menus, charts, filters, report drill-down links, imports, shortcuts and consumer-module entry points implementing that owner function. Never create consumer aliases. Missing/invalid effective permission must fail closed.
- **Invocation security:** Even when UI is hidden, direct route calls, offline queue handlers, imports, sync replay and service calls must independently enforce effective module, submodule and function keys, assigned active device/user, role, plan and document access. For eligible denials show access restriction or plan upgrade without leaking private content. A visible key value `1` alone never grants role permission.
- **Strict branch isolation:** All processing is from the local authorized active `branch_id`, bound to its tenant/device identity. Never query or display other branch invoices, employees, payees, profits, stock, expenses or reports. No all-branches comparisons or filters in POS; future inter-branch stock transfer exception is separate and does not permit financial access.
- **Offline-first:** All business reads, writes, decisions, approvals, recognition and local presentation use the existing encrypted SQLite and shared database lifecycle. Hosting only supports backup, synchronization and centrally managed configuration distribution; ordinary business actions never await hosting. Source-linked transactions must be retry-safe and not post twice.
- **Financial separation:** One business cost can appear in Expenses, Cash, Dashboard and Reports but has one recognized expense source. Cash owns real physical custody/outflow; Credit owns eligible supplier payable allocations; Employees owns payroll; Purchase owns procurement/landed cost; Assets owns equipment events; Returns owns refunds; Reports owns full analytics. Pending digital claims, drafts, promises, owner drawings, loan principal, advances and capital goods are not ordinary recognized operating costs.
- **Reuse:** Use existing `AppDatabase`, `AppDataProvider`, local system sync, UI Kit, global theme and authorized owner services. No duplicated payment engine, standalone expense SQLite manager, importer, report engine, API endpoint or folder hierarchy is approved here.

## B. Submodule Functional Tables

### 1. Overview

**Purpose:** A branch-local, read-only expense summary and restricted shortcuts; never replace Dashboard or Reports.

**Display items:** Branch label, daily and monthly expense totals, due and pending bills, approval and reimbursement counts, upcoming charges, category and budget snapshots, recent activity.

**Submodule visibility key:** `expenses.overview` (Proposed, unverified in actual feature catalog). Disabled means all related tabs, buttons, shortcuts, chart actions and deep links are inaccessible; direct invocation must still validate the owner key.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Expenses overview workspace, recent activity & permission-gated quick actions | Intention: Present the active-branch Expenses landing workspace and role-filtered navigation. Covers opening Overview, listing recent recognized expenses with approval/paid states, and rendering quick actions only for enabled and permitted Expense functions. | `expenses.overview.open` | Expenses / Overview | Expenses; Home; More; Administration; Dashboard | Activated branch and local access policy to overview. | Proposed |
| Current Branch Expense Summary | Intention: Provide the existing peer-referenced branch-local summary and gated drill-down Covers: One branch recognized costs to owner summary; never all-branches. | `expenses.overview.branch_expense_summary` | Expenses / Overview | Branches / Branch Performance; Dashboard | One branch recognized costs to owner summary; never all-branches. | Proposed |
| Daily/monthly OPEX totals, pending bills, recurring/claim previews & budget usage | Intention: Summarize current-branch recognized operating expenses separately from unpaid obligations and forecasts. Covers date-bounded daily/monthly totals, unpaid operating service bills, upcoming recurring forecast previews, staff reimbursement counts, and budget utilization. | `expenses.overview.daily_monthly_totals` | Expenses / Overview | Dashboard; Reports & Analytics; Bills & Due Tracking; Credit & Dues; Recurring Expenses; Staff Reimbursements; Employees; Budget & Reports | Approved operating expense sources to local period aggregate. | Proposed |
| Approval Queue Counter | Intention: Count pending, rejected and returned review items based on actor authority Covers: Local approval cases to permitted review link. | `expenses.overview.pending_approvals` | Expenses / Overview | Approvals & Controls | Local approval cases to permitted review link. | Proposed |
| Category Distribution Preview | Intention: Show a compact category split. Covers: defer detailed historical charts to Reports (One canonical categorized expense aggregate to short preview). | `expenses.overview.category_preview` | Expenses / Overview | Dashboard; Budget & Reports | One canonical categorized expense aggregate to short preview. | Proposed |

### 2. Expense Entry

**Purpose:** Capture non-procurement operating business costs once, with evidence and controlled recognition; avoid duplicates of other owners.

**Display items:** New expense, category, payee, date, notes, amount, payment route, attached receipt, drafts, approval, source links, import and history.

**Submodule visibility key:** `expenses.expense_entry` (Proposed, unverified in actual feature catalog). Disabled means all related tabs, buttons, shortcuts, chart actions and deep links are inaccessible; direct invocation must still validate the owner key.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Expense entry workspace, general expense creation, draft editing & category/payee setup | Intention: Capture and classify branch-local non-procurement operating expenses. Covers searching entries, creating/editing general expense drafts (rent, utilities, fuel, cleaning, stationery), managing operating cost categories, and linking payees or eligible Supplier records. | `expenses.expense_entry.create_expense` | Expenses / Expense Entry | Expenses; Overview; Cash Handling; Reports; Suppliers | Actor, amount and category validation to unposted source. | Proposed |
| Reject Wrong Domain | Intention: Route stock purchases, payroll calculation, refunds, owner drawings and capital assets to their owner modules Covers: Expense type and source-owner determination to allow or redirect. | `expenses.expense_entry.ownership_classification` | Expenses / Expense Entry | Purchase; Employees; Returns; Assets; Cash | Expense type and source-owner determination to allow or redirect. | Proposed |
| Receipt attachment, period & duplicate validation, category split & payment route intent | Intention: Validate expense evidence, accounting period, and cost allocation before approval. Covers attaching protected photo/PDF receipts, enforcing incurred date/period rules, splitting one invoice across categories without double counting, recording intended payment route, and blocking duplicate bills. | `expenses.expense_entry.attach_receipt` | Expenses / Expense Entry | Approvals & Controls; Bills & Due Tracking; Reports; Budget & Reports; Cash Handling; Credit & Dues | Local user-selected evidence to source link. | Proposed |
| Submit for approval, recognize approved operating cost & request compensating correction | Intention: Separate operating expense recognition from physical cash payout and govern post-recognition adjustments. Covers submitting completed drafts for review, recognizing approved operating costs once, and routing post-recognition corrections through audited compensating entries. | `expenses.expense_entry.recognize_cost` | Expenses / Expense Entry | Approvals & Controls; Reports; Dashboard; Cash Handling | Approved source identity to one categorized cost record. | Proposed |
| Cross-Owned Source Recognition | Intention: Reflect finalized Employees payroll or Assets maintenance cost exactly once by owner reference, not a second manual charge Covers: Future approved source identity to one eligible operating-cost link. | `expenses.expense_entry.source_cost_link` | Expenses / Expense Entry | Employees; Assets & Maintenance; Reports | Future approved source identity to one eligible operating-cost link. | Future |
| Excel and CSV Bulk Expense Import | Intention: Reuse Administration import validation and role gate only after an approved Expenses dataset extension Covers: Future import mapping to inspected, confirmed local business entry; current v1 importer lacks Expenses. | `expenses.expense_entry.bulk_import_expenses` | Expenses / Expense Entry | Administration / Data Management | Future import mapping to inspected, confirmed local business entry; current v1 importer lacks Expenses. | Future |

### 3. Recurring Expenses

**Purpose:** Control repeat operating commitments without automatic unverified recognition or payment.

**Display items:** Rent, EB/electricity, Internet, software subscription and service charge schedules, dates, frequency, alerts, amount, skipped cycles, generated bills.

**Submodule visibility key:** `expenses.recurring_expenses` (Proposed, unverified in actual feature catalog). Disabled means all related tabs, buttons, shortcuts, chart actions and deep links are inaccessible; direct invocation must still validate the owner key.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Recurring expense schedule setup, edit/pause, contract renewal alerts & archival | Intention: Manage repeat operating commitments (rent, electricity, internet, subscriptions) without retroactive mutation. Covers browsing schedules, defining payee/cycle/dates, pausing or archiving future occurrences, and flagging approaching contract renewals or fee changes. | `expenses.recurring_expenses.create_schedule` | Expenses / Recurring Expenses | Overview; Expenses; Bills & Due Tracking; Reports; Administration / Business Settings | Validated schedule definition to local prospective charges. | Proposed |
| Idempotent cycle draft generation & variable bill amount confirmation | Intention: Generate exactly one reviewable expense/bill draft per due recurrence cycle without auto-paying. Covers idempotent cycle draft creation across offline retries and requiring actual bill verification for variable utility charges before recognition. | `expenses.recurring_expenses.generate_cycle_draft` | Expenses / Recurring Expenses | Expense Entry; Bills & Due Tracking; Administration / Backup & Sync | Schedule and cycle identity to a single draft, not a payment. | Proposed |
| Upcoming recurring due calendar, local reminders, cycle skip/deferral & audit trail | Intention: Track upcoming recurring commitments, notify staff locally, and log skipped or paid cycles. Covers forecast calendar views, offline lead-time reminders, authorized cycle skips with reason, and chronological recurrence history. | `expenses.recurring_expenses.due_calendar` | Expenses / Recurring Expenses | Overview; Budget & Reports; Dashboard; Expenses; Approvals & Controls; Reports | Pending schedule occurrences to forecast list. | Proposed |

### 4. Bills & Due Tracking

**Purpose:** Track operating service invoices and their verified unpaid or paid state while Credit owns authoritative supplier settlement where eligible.

**Display items:** Bill list, due dates, references, receipt attachments, payees, dispute state, paid amount, remaining amount, pending bank/UPI verification and settlement history.

**Submodule visibility key:** `expenses.bills_due_tracking` (Proposed, unverified in actual feature catalog). Disabled means all related tabs, buttons, shortcuts, chart actions and deep links are inaccessible; direct invocation must still validate the owner key.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Operating service bill register, expense source link, due terms & receipt preview | Intention: Register non-stock operating service invoices and link them once to recognized expenses. Covers listing operating bills, capturing bill numbers/due dates/terms, linking recurring or direct expenses, and previewing attached receipt evidence. | `expenses.bills_due_tracking.register_bill` | Expenses / Bills & Due Tracking | Expenses; Overview; Credit & Dues; Expense Entry; Recurring Expenses; Dashboard; Approvals & Controls | Verified operating bill evidence to expense-source obligation. | Proposed |
| Unpaid/part-paid bill status, overdue alerts, bill dispute hold & settlement timeline | Intention: Monitor unpaid operating service bills and disputes distinctly from confirmed payouts. Covers displaying recognized vs confirmed paid vs pending digital claim balances, alerting on overdue service bills, holding disputed invoices, and showing settlement history. | `expenses.bills_due_tracking.outstanding_status` | Expenses / Bills & Due Tracking | Expenses; Dashboard; Credit & Dues; Overview; Approvals & Controls; Suppliers; Reports | Expense source and accepted payment refs to status. | Proposed |
| Service bill payout request, Cash/UPI settlement link & Credit payable handoff | Intention: Coordinate service bill disbursement with Cash Handling and eligible payables with Credit & Dues. Covers initiating approved payout intents, consuming verified Cash or noncash payment confirmations, and handing off eligible vendor service bills to Credit. | `expenses.bills_due_tracking.payment_request` | Expenses / Bills & Due Tracking | Cash Handling; Credit & Dues; Reports; Administration; Credit & Dues / Supplier Dues; Suppliers | Approved bill to owner payment workflow. | Future |

### 5. Staff Reimbursements

**Purpose:** Control employee-paid shop costs and claim settlement, not employee payroll, advances, salary calculations or payslips.

**Display items:** Claimant and branch, business purpose, claim amount, receipt, review state, approved amount, verified payout, outstanding reimbursement, rejection reason and history.

**Submodule visibility key:** `expenses.staff_reimbursements` (Proposed, unverified in actual feature catalog). Disabled means all related tabs, buttons, shortcuts, chart actions and deep links are inaccessible; direct invocation must still validate the owner key.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Staff reimbursement claim submission, branch claimant verification, receipt & duplicate check | Intention: Allow active-branch employees to submit business-expense reimbursement claims distinct from payroll advances. Covers verifying current-branch staff eligibility, capturing purpose/amount/receipt, checking duplicate claim attestations, and supporting draft cancellation/resubmission. | `expenses.staff_reimbursements.submit_claim` | Expenses / Staff Reimbursements | Expenses; Employees; Employees / Staff Directory; Branches; Expense Entry; Approvals & Controls | Employee identity, reason and amount to unapproved claim. | Proposed |
| Claim approval routing, operating cost recognition, Cash payout request & private timeline | Intention: Route staff claims through Expenses approval, recognize the business cost once, and track repayment status. Covers central approval handoff, single OPEX cost recognition, requesting Cash/noncash claimant payout, tracking paid status, and protecting claimant privacy. | `expenses.staff_reimbursements.recognize_claim_cost` | Expenses / Staff Reimbursements | Approvals & Controls; Employees; Expense Entry; Reports; Cash Handling; Employees / Staff Documents & History | Approved claim amount and source to one recognized cost. | Proposed |

### 6. Approvals & Controls

**Purpose:** Govern role-limited approvals, evidence validation, source locking, exception review and corrections; Administration owns role policy itself.

**Display items:** Reviewer queue, amount thresholds, receipt status, creator and approver, rejection reason, exception flags, audit history and approved expense.

**Submodule visibility key:** `expenses.approvals_controls` (Proposed, unverified in actual feature catalog). Disabled means all related tabs, buttons, shortcuts, chart actions and deep links are inaccessible; direct invocation must still validate the owner key.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Approval inbox, role threshold & separation-of-duties check, approve/reject/return | Intention: Enforce role-based financial governance over operating expenses and staff claims. Covers evaluating synced role/plan amount thresholds, prohibiting self-approval where required, verifying receipt evidence, and approving, rejecting with reason, or returning drafts for correction. | `expenses.approvals_controls.approve_expense` | Expenses / Approvals & Controls | Expenses; Administration / Access & Security; Expense Entry; Bills & Due Tracking; Staff Reimbursements; Suppliers; Employees; Administration | Reviewer decision to approved source; no direct cash payout. | Proposed |
| Recognized expense lock, exception queue, compensating correction approval & audit trail | Intention: Prevent tampering with recognized expenses and audit all financial review decisions. Covers locking posted expenses against silent edits/deletes, queuing duplicate/missing-bill/overrun exceptions, approving compensating adjustments, guarding receipt privacy, and logging full audit history. | `expenses.approvals_controls.audit_history` | Expenses / Approvals & Controls | Reports; Expenses; Cash Handling; Budget & Reports; Expense Entry; Administration / System & Maintenance; Employees; Administration | Local workflow transitions to read-only trace. | Proposed |

### 7. Budget & Reports

**Purpose:** Own expense-specific budgets and short operational variance previews. Reports & Analytics owns deep history, P&L, exports and full analytical reports.

**Display items:** Category budgets, expense utilization, period comparison preview, expected recurring commitments, limit warnings, category mix, report navigation and incomplete-data warning.

**Submodule visibility key:** `expenses.budget_reports` (Proposed, unverified in actual feature catalog). Disabled means all related tabs, buttons, shortcuts, chart actions and deep links are inaccessible; direct invocation must still validate the owner key.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Category budget workspace, period budget creation & versioned budget revision | Intention: Define and maintain active-branch operating expense budgets by category and period. Covers viewing budget summaries, setting category period limits, and recording versioned budget revisions with reason and approval history. | `expenses.budget_reports.create_category_budget` | Expenses / Budget & Reports | Expenses; Dashboard; Administration / Business Settings; Approvals & Controls | Approved category limits to local budget plan. | Proposed |
| Actual-vs-budget comparison, utilization tracking, overspend alert & variance notes | Intention: Monitor real-time operating cost consumption against approved category budgets. Covers comparing recognized OPEX actuals with matched budgets, displaying remaining/over-limit utilization, triggering overspend approval warnings, and recording reviewer variance notes. | `expenses.budget_reports.actual_vs_budget` | Expenses / Budget & Reports | Dashboard; Reports; Overview; Expenses; Expense Entry; Approvals & Controls | Expense source aggregates and approved limits to local variance. | Proposed |
| Recurring commitment forecast, period/category preview, coverage notice & Reports handoff | Intention: Present lightweight branch expense previews and hand off deep financial analytics to Reports & Analytics. Covers forecasting upcoming recurring commitments, showing compact period trends and category mix, labeling incomplete source coverage, and navigating to Reports. | `expenses.budget_reports.reports_handoff` | Expenses / Budget & Reports | Recurring Expenses; Overview; Dashboard; Reports; Reports & Analytics | Active local date/category context to future Reports-owned function. | Future |
| Operating Cost Inclusion Policy | Intention: Exclude supplier stock purchases, asset acquisition, drawing, loan principal and refundable transfers Covers: Business source classification to included/excluded warning. | `expenses.budget_reports.operating_scope` | Expenses / Budget & Reports | Purchase; Assets; Cash; Reports | Business source classification to included/excluded warning. | Proposed |

## C. Cross-Module Dependency Matrix

Each row has exactly one owner canonical key. Consumer modules show, call or navigate to that owner's function and must honor all effective visibility and authorization gates.

| Canonical function key | Primary owner | Consumers | Expected interaction |
| --- | --- | --- | --- |
| `expenses.overview.branch_expense_summary` | Expenses / Overview | Branches / Branch Performance; Dashboard | Use one current-branch summary; no cross-branch expenses. |
| `expenses.overview.daily_monthly_totals` | Expenses / Overview | Dashboard; Reports & Analytics | Supply owner-calculated local period totals for display, not a second ledger. |
| `expenses.expense_entry.recognize_cost` | Expenses / Expense Entry | Dashboard; Reports; Cash Handling | Recognize one approved operating cost; payout remains independently verified. |
| `expenses.expense_entry.source_cost_link` | Expenses / Expense Entry | Employees; Assets & Maintenance | Future Integration: finalized payroll/maintenance source linked exactly once. |
| `expenses.expense_entry.bulk_import_expenses` | Expenses / Expense Entry | Administration / Data Management | Future Integration: reuse existing Admin import workflow after approved Expenses mapping. |
| `admin.data_management.validate_import` | Administration / Data Management | Expenses / Expense Entry | Currently works on approved v1 datasets only; Expenses input is not yet supported. |
| `admin.data_management.confirm_local_import` | Administration / Data Management | Expenses / Expense Entry | Reuse Admin local authorization, preview and atomic import once expenses added. |
| `employees.salary_payroll.payroll_finalize_lock` | Employees / Salary & Payroll | Expenses / Expense Entry | Future finalized payroll is owner source; Expenses does not calculate pay. |
| `employees.salary_payroll.payroll_payment_status` | Employees / Salary & Payroll | Expenses; Cash Handling | Do not mistake salary payout/advance for reimbursement. |
| `cash.payments.record_expense_cash_payment` | Cash Handling / Cash In / Out | Expenses / Bills & Due Tracking; Staff Reimbursements | Future actual cash out once, linked to approved operating cost. |
| `cash.payments.petty_cash_payout` | Cash Handling / Cash In / Out | Expenses / Expense Entry | Physical custody disbursement is not an extra expense. |
| `cash.payments.record_salary_cash_payment` | Cash Handling / Cash In / Out | Employees; Expenses | Future confirmed payroll cash payout; salary source is Employees. |
| `credit.supplier_dues.supplier_outstanding` | Credit & Dues / Supplier Dues | Expenses / Bills & Due Tracking; Suppliers | Reuse only eligible Credit-owned payables; service-bill eligibility needs approval. |
| `credit.settlements.allocate_supplier_payment` | Credit & Dues / Adjustments & Recovery | Expenses / Bills & Due Tracking | Future verified disbursement allocation once, no payment promise settlement. |
| `purchase.invoices.capture_additional_charges` | Purchase / Purchase Invoices | Expenses / Expense Entry; Reports | Procurement-attributable freight/loading belongs in Purchase landed cost. |
| `suppliers.supplier_directory.search_supplier` | Suppliers / Supplier Directory | Expenses / Expense Entry | Reuse supplier master, never copy profile/credit ledger. |
| `expenses.recurring_expenses.generate_cycle_draft` | Expenses / Recurring Expenses | Expense Entry; Bills & Due Tracking | Future-dated cycle creates draft only, no automatic payout. |
| `expenses.staff_reimbursements.submit_claim` | Expenses / Staff Reimbursements | Employees; Cash Handling | Employee is claimant; Expenses owns reimbursement claim, Cash payout. |
| `expenses.approvals_controls.approve_expense` | Expenses / Approvals & Controls | Expense Entry; Staff Reimbursements; Bills | One review event and approval key for recognized cost. |
| `expenses.budget_reports.actual_vs_budget` | Expenses / Budget & Reports | Dashboard; Reports | Short current-branch budget preview only; Reports owns deep analysis. |
| `expenses.budget_reports.reports_handoff` | Expenses / Budget & Reports | Reports & Analytics | Future filters to Reports-owned detailed output; Reports keys need verification. |
| `expenses.expense_entry.ownership_classification` | Expenses / Expense Entry | Sales; Orders; Inventory; Returns; Purchase | Redirect owner-domain transactions; no duplicate invoice, stock or refund entries. |
| `expenses.budget_reports.operating_scope` | Expenses / Budget & Reports | Purchase; Assets; Cash; Reports | Exclude capital, stock purchases, loan principal and owner drawings from OPEX. |
| `expenses.approvals_controls.audit_history` | Expenses / Approvals & Controls | Administration; Employees | Reuse role/branch access decisions; block unauthorized attachment deep links. |

### Business Owner Boundaries (All 15 Direct Feature Modules)

| Module | Responsibility outside Expenses | Expected interaction or Future Integration |
| --- | --- | --- |
| Administration | System controls, local import engine, access and sync | No second importer or role registry; existing v1 importer has no expenses dataset. |
| Assets & Maintenance | Equipment acquisition and maintenance lifecycle | Future asset source to one eligible expense recognition; assets documentation absent. |
| Branches | Active branch profile and controlled branch transfer | Read Expenses current branch only, no cross-branch finance. |
| Cash Handling | Physical drawer money, custody, payout evidence | Expense records cost reason; Cash owns actual cash movement. |
| Credit & Dues | Receivable/payable balances, due ageing and settlement allocation | Expense service bills become Credit liabilities only with approved source contract. |
| Customers | Customer identity, loyalty and customer relationships | No customer credit/return ledger is an expense. |
| Dashboard | Branch-scoped KPI and chart display | Consume owner aggregates only; no duplicate approval/report calculations. |
| Employees | Staff identities, payroll, incentives, advances and payslips | Expenses owns business reimbursements, not salary calculation. |
| Inventory & Stock | Stock movements, stock counting and product balances | Stock purchases/adjustments are not generic overhead. |
| Orders & Tables | Open orders, tables, kitchen and sales handoff | Open order is not operating cost or money moved. |
| Purchase | Procurement and attributable purchase charges | Keep freight/landing cost under Purchase and prevent double entry. |
| Reports & Analytics | Detailed report, P&L, export and long-range comparison | Expense budget preview only; detailed report/exports stay Reports-owned. |
| Returns & Refunds | Customer and supplier returns and refunds | Never classify return payouts as operating overhead. |
| Sales & Billing | Sales invoices, collection and billing history | No sale discount or collection should be posted as expense. |
| Suppliers | Supplier master, sourcing, quotations and contact information | Use permitted supplier references; no duplicate supplier/payable master. |

**Shared synchronization/UI:** The existing local `AppDatabase`, `AppDataProvider`, activated feature catalog and shared sync should be reused. Expense feature-key enforcement and business transaction integration remain Proposed/Future, not implemented.

## D. Functional Acceptance Criteria

1. A disabled module, submodule or function disappears from all Expenses and consumer-module entry points, and a forged direct invocation is denied before data access. Local role and plan validation is independent of visibility.
2. Every source, receipt, claimed staff identity, aggregate, export and sync operation is restricted to the one activated `branch_id`. Another branch's record ID must be rejected without revealing its content.
3. A rent/utility cost recognized once must not be recognized again when Cash, Bank/UPI or Credit records a verified payment. Retried UI submissions and later sync cannot double-post.
4. Draft, forecast, unapproved, pending digital claim, recognized, paid, part-paid and disputed states remain distinguishable.
5. Purchase stock invoice, purchase-attributable freight, salary calculation, customer refund, owner drawing, loan principal and capital asset acquisition never become duplicate general operating expenses.
6. A finalized Employees payroll or Assets maintenance source may be reflected as a single cost in Expenses only through a future approved immutable owner-source link.
7. Staff reimbursement requires current-branch employee verification, business purpose, receipt/policy checks and Expense approval; confirmed payout is owned by Cash or approved noncash settlement.
8. Recurring rent/internet/EB or subscription schedule produces at most one reviewable draft per period, with actual amount confirmation for variable charges, never automatic cash out.
9. A partially paid service bill retains the original recognized amount, independent confirmed paid amount, remaining due and any pending digital claim.
10. Approved budget-versus-actual reports use the same period, category and expense recognition basis. Detailed Reports/P&L/export is owned only by Reports & Analytics.
11. Evidence and role restrictions apply to direct attachment requests as well as visible buttons. History retains submitted-by, reviewer, reason and controlled correction/reversal lineage.
12. Expense Excel/CSV import is unavailable until a separately approved Expenses mapping extends existing Admin import with branch, plan, duplicate and atomic verification. Existing import support must not be overstated.
13. Disabled canonical owner keys in another module must hide the corresponding cross-module action; do not make an alias feature key.
14. A future Android/Windows implementation must be verified with local database, offline, permission, duplicate-source and payment/reconciliation tests. This documentation alone is not such verification.

## E. Open Decisions / Conflicts / Needs Verification

| Ref | Topic | Open issue or resolution |
| --- | --- | --- |
| NV-01 | Feature key catalog | Actual hosted feature_code values and submodule/function seeds for expenses.* not verified. |
| NV-02 | Runtime permission enforcement | Read of app_features exists; complete function/service/deep-link enforcement is not verified. |
| NV-03 | Expense screens and services | Current expenses folder contains only .gitkeep, with no expense-specific implementation. |
| NV-04 | Reports owner key | Reports Functional Expectation.md missing; no Reports analytical key can be assumed. |
| NV-05 | Assets owner key | Assets Functional Expectation.md missing; cost handoff remains unapproved. |
| NV-06 | Service bill and Credit ownership | Supplier payable specification is mainly Purchase-origin; Expense-origin service-bill routing needs approved rules. |
| NV-07 | Digital payment verification | Cash physical payment contract exists as proposal; UPI/bank confirmation owner, reliability and reversal policy unresolved. |
| NV-08 | Payroll cost recognition | Finalization, salary advances, timing of cost recognition and separation from reimbursements need accounting approval. |
| NV-09 | Purchase extra charges | Shared freight versus invoice-attributable landed cost needs explicit allocation policy. |
| NV-10 | Maintenance cost recognition | Which service maintenance charges are operational versus capital requires Assets policy and owner linkage. |
| NV-11 | Evidence handling | Receipt storage, local encryption, file-type/size limits, retention and sync rules require approval. |
| NV-12 | Budget/tax/period policy | Category taxonomy, tax, period locking, budgets, thresholds and recognized-versus-paid basis need sign-off. |
| NV-13 | Recurrence rules | Cycle frequencies, reminders, variable invoices and offline notification behavior need approval. |
| NV-14 | Expense import | Admin DataImportService currently supports existing v1 datasets, not Expenses; extension needs approval. |
| NV-15 | Complete conversation transcripts | Other module conversations were partially available via project summaries; direct chat URLs not independently verified. |
| NV-16 | Cash namespace naming | Cash document establishes cash.payments for Cash In / Out; earlier peers call it Payments; retain its canonical key. |
| NV-17 | Missing feature fail-closed behavior | Need device-level test that absent or disabled key denies all UI and direct service paths. |
| NV-18 | Implementation verification | No Expense business runtime, Android/Windows build, integration test or deployment is established by this document. |

## F. Source References and Verification Scope

### Inspected Repository Sources

- [Agent instructions](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/AGENTS.md), [AI rules](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/AGENT_RULES.md), [Project context](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/PROJECT_CONTEXT.md).
- [Existing Expenses folder](https://github.com/mani-baskar/App_Kallah_POS/tree/v1.0.1/lib/features/expenses) (before this write, only `.gitkeep`); [Expenses module JSON](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/Data%20Inject/Modules/Expenses.json).
- [App navigation](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/app.dart), [AppDataProvider](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/app_data_provider.dart), [AppDatabase](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/app_database.dart), [System Sync](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/system_sync/system_sync.dart).
- [Existing Administration importer](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/data_import_service.dart), [Sales service](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_service.dart), [Inventory service](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/inventory_service.dart) and [Orders service](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_service.dart).

### Related Module Functional Expectation Files Inspected (Read Only)

- [administration](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [branches](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/branches/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [cash](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/cash/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [credit_dues](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/credit_dues/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [customers](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/customers/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [employees](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/employees/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [inventory](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [orders](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [purchase](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/purchase/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [returns](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/returns/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [sales](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.
- [suppliers](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/suppliers/Functional%20Expectation.md) — cross-referenced owner and dependency contracts.

**Missing related expectation files at the inspected branch snapshot:** `lib/features/assets/Functional Expectation.md`, `lib/features/dashboard/Functional Expectation.md`, `lib/features/reports/Functional Expectation.md`. All are **Needs Verification**, and no unknown key was invented for them.

### Related Project Conversation Topics

- Expenses Module Development, 21 November 2026: seven submodule outline, general expense scope, recurring charges, bill attachments, staff reimbursement, approval, budget, Excel/CSV intention and no duplicate business transaction.
- Dashboard Module Overview, 21 November 2026: strict one-branch scope, Expenses category preview, source-owned KPIs and restricted cross-module navigation.
- Cash Handling, Credit & Dues, Employees, Purchase, Suppliers, Inventory & Stock, Returns & Refunds, Sales & Billing, Orders & Tables, Branches, Customers, Administration, Reports & Analytics and Assets & Maintenance discussions, October–November 2026: ownership, billing/cost separation and shared function usage. Direct verified chat URLs or complete verbatim transcripts were not available; do not fabricate them.

### Coverage and Change Boundary

- **Submodules:** 7; **Expense-specific implemented submodules:** 0.
- **Unique Expenses-owned canonical function rows:** 25; Implemented: 0; Proposed: 21; Future: 4.
- **Cross-module dependency matrix rows:** 24; primary owner boundary rows: 15 (all 15 direct business modules).
- **Tracked Needs Verification items:** 18.
- **Approved modification:** Only `lib/features/expenses/Functional Expectation.md`; no code, database, API, feature configuration, other file or folder change and no runtime test claim.
