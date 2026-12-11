# KALLAH POS — Credit & Dues Module Functional Expectation

> **Repository:** `mani-baskar/App_Kallah_POS`  
> **Branch:** `v1.0.1`  
> **Output:** `lib/features/credit_dues/Functional Expectation.md`  
> **Review date:** 2026-11-21  
> **Inspected branch baseline:** `562b8f923e982d5cfbf368d55f962d8b506eb3d5`  
> **Scope:** Documentation only; no code, schema, configuration, API, system-sync or hosting modification is approved.

## A. Module Overview

**Module name:** Credit & Dues. **Purpose:** provide one source of truth for the authorized branch's customer receivables, supplier payables, due dates, collection allocation, disputed balances, customer reminders, supplier owner-acknowledged payments and bad-debt recovery. **Short description:** a locally processed operational ledger and workflow contract consumed by other modules without duplicating invoice posting, payment execution, return decisions or customer/supplier master records.

**Approved existing-at-delivery folder:** `lib/features/credit_dues/` (explicit approval in this conversation permits creating only this folder and its `Functional Expectation.md`). **Proposed feature namespace:** `credit` from provisional references in existing module documents, **Needs Verification** against the eventual local/catalog module ID. Folder name does not automatically define the canonical module ID.

**Total proposed submodules: 7. Implemented Credit & Dues submodules: 0.** The seven named sections are this conversation's scope proposal; none is an implemented Credit UI on the inspected branch.

| # | Submodule | Proposed `module.submodule` visibility key | Existing Credit-specific implementation |
| --- | --- | --- | --- |
| 1 | Overview | `credit.overview` | None; Proposed / Future |
| 2 | Customer Credits | `credit.accounts` | None; Proposed / Future |
| 3 | Supplier Dues | `credit.supplier_dues` | None; Proposed / Future |
| 4 | Collections & Payments | `credit.collections` | None; Proposed / Future |
| 5 | Due Management | `credit.due_management` | None; Proposed / Future |
| 6 | Reminders & Follow-ups | `credit.follow_up` | None; Proposed / Future |
| 7 | Adjustments & Recovery | `credit.settlements` | None; Proposed / Future |

### Verified implementation baseline and status rules

- **Implemented shared facilities (not Credit):** local SQLite module/feature snapshot access through `AppDataProvider` and `app_database.dart`; validated tenant/branch/device-scoped `SystemSync`; shared business `SyncEngine`; common navigation/submodule templates and a WhatsApp share helper.
- **Implemented external Sales operations:** `SalesService` supports posted unpaid credit sales, sale-linked confirmed cash collections and pending noncash claims; `sales_payments_page.dart` supplies invoice-level collection UI. These facts do **not** establish a working Credit receivables module.
- **Unimplemented Credit operations:** Credit screen/service, independent Credit module metadata, Credit-specific local feature keys/enforcement, customer/supplier outstanding ledger, ageing, partial/multi-invoice allocations, supplier-owner confirmation and write-off/recovery. Cash, Purchase and Returns owning operational services were also not present in their placeholder folders.
- **Status:** `Implemented` means the exact external owner function was found in existing code, not that this Credit screen or its feature toggle works; `Proposed` denotes specified but not implemented Credit work; `Future` depends on an additional approved service, contract or policy. A missing or conflicting reference is marked **Needs Verification** rather than treated as implementation.

### Architecture and visibility rules

1. **Strict offline-first:** all business reads, calculations, eligibility checks, monetary actions, audits and queued changes must operate locally against authorized SQLite. Hosting database access is limited to backup, sync and centrally managed configuration distribution, not live operational processing.
2. **Single authorized branch:** obtain active `branch_id` and tenant/device identity from activation/local SQLite and enforce them on every page, function, payment reference, lookup, import, report handoff and sync item. Reject another branch's IDs. The POS must not show cross-branch or all-branches filters, staff, profits, invoices, inventory, sales, payments or financial aggregates; any future multi-branch analytics requires a separate app.
3. **Visibility hierarchy:** effective local SQLite `app_modules` configuration uses 0 = Hide, 1 = Show for modules. `app_features` controls submodules (for example `credit.follow_up`) and functions (for example `credit.follow_up.customer_due_reminder`). If 0, hide or disable every related tab, button, menu, option, chart, action, shortcut, deep link and indirect entry point in all consuming modules.
4. **Runtime authorization:** a visible `1` never bypasses branch, staff role, device, plan, function or approval requirements. Revalidate on direct invocation and every business mutation. Fail closed when locally cached policy evidence is missing; show access restriction/plan upgrade guidance where applicable.
5. **Single canonical key:** use lowercase snake_case dot-separated `<owner_module>.<owner_submodule>.<function>` names. One owner per business function, even when displayed in other modules. Consumers must invoke that owner key, not mint a new duplicate toggle. Provisional aliases in older draft documents must be reconciled, not registered alongside the final key.
6. **Financial source separation:** Sales owns invoice issue and existing sale-linked collection posting; Purchase owns posted supplier invoice issue; Customers/Suppliers own profile lifecycle; Cash owns physical money and payment evidence; Returns owns return/refund/credit-note authorization; Credit owns due balance, terms, ageing, allocation, follow-up and authorized debt adjustment; Reports owns deep analytics; Administration owns policy/system control.
7. **No premature balance changes:** a PO, draft/held sale, reminder, promise, pending UPI/card claim, unapproved return, supplier collector claim, payment schedule or receipt acknowledgement is not paid/settled money. Apply source-linked posted obligations and approved confirmed payments/credit adjustments once; record retries, pending/declined states and corrections with audit lineage.
8. **Reuse:** consume existing SalesService, shared UI, branch/permission infrastructure and eventual Cash/Purchase/Returns owners. No duplicate database connection, payment engine, stock movement, financial posting or sync transport is approved by this document.

## B. Submodule Functional Tables

Each submodule key gates its section. For a function owned by another module, the consumer section and the owner module/submodule/function must all pass permission checks. Tables describe intended workflows, **not** new code that has already been shipped.

### 1. Overview

**Purpose:** Provide an actionable local summary of receivables, payables, overdue exposure and pending confirmations without recreating Dashboard or detailed analytical reporting.

**Display items:** Active branch, total receivables, total payables, net outstanding, today's dues, ageing alerts, upcoming payouts, pending supplier acknowledgements, recent allocations and quick actions.

**Submodule visibility key:** `credit.overview` (**Proposed**; 0 hides or disables all local entry points; 1 still requires each canonical function's separate permission and plan checks).

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Credit & Dues overview workspace, net position, recent activity & quick actions | Intention: Provide the active-branch Credit & Dues landing dashboard and gated shortcuts. Covers opening the workspace, comparing informational net receivables vs payables, showing recent allocations/settlements and local sync freshness, and offering role-permitted quick actions. | `credit.overview.open` | Credit & Dues / Overview | Credit & Dues; Home; More; Dashboard; Cash Handling; Administration | Activated local module/feature state to gated page. | Proposed |
| Total receivables | Intention: Show authoritative open customer balance excluding unverified money and drafts Covers: Posted Sales receivables minus Credit-approved allocations and credits to local total. | `credit.overview.total_receivables` | Credit & Dues / Overview | Dashboard; Credit & Dues; Reports | Posted Sales receivables minus Credit-approved allocations and credits to local total. | Proposed |
| Total payables | Intention: Show current-branch supplier obligations, excluding unposted purchase orders Covers: Posted Purchase invoices minus accepted payments and credits to due total. | `credit.overview.total_payables` | Credit & Dues / Overview | Dashboard; Purchase; Suppliers | Posted Purchase invoices minus accepted payments and credits to due total. | Proposed |
| Overdue summary | Intention: Display due counts and amounts from a common ageing rule Covers: Effective due dates and open amounts to overdue badges. | `credit.overview.overdue_summary` | Credit & Dues / Overview | Dashboard; Due Management | Effective due dates and open amounts to overdue badges. | Proposed |
| Today's receivables/payables & upcoming supplier payout schedule | Intention: Highlight immediate daily collection and supplier payment commitments for the active branch. Covers listing customer receivables and supplier payables due today alongside upcoming scheduled supplier disbursements. | `credit.overview.due_today` | Credit & Dues / Overview | Credit & Dues; Due Management; Purchase; Suppliers | Current-branch schedule to attention queue. | Proposed |
| Pending acknowledgements | Intention: Show unresolved direct or collection-person supplier receipt claims, not paid amounts Covers: Future supplier-owner claims to pending review count. | `credit.overview.pending_acknowledgements` | Credit & Dues / Overview | Suppliers; Cash Handling | Future supplier-owner claims to pending review count. | Future |

### 2. Customer Credits

**Purpose:** Own customer credit policy, exposure, limits, due terms, itemized receivables and restrictions, while Sales exclusively originates invoices.

**Display items:** Customer selector, credit limit, used/available exposure, open invoices, overdue dates, statement, terms, credit restrictions and reviewed limit changes.

**Submodule visibility key:** `credit.accounts` (**Proposed**; 0 hides or disables all local entry points; 1 still requires each canonical function's separate permission and plan checks).

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Customer credit accounts workspace, receivable capture & repayment terms | Intention: Manage customer credit accounts and originate receivables from posted Sales credit bills. Covers listing branch customer credit accounts, configuring repayment due terms, and capturing exactly one receivable per posted unpaid Sales invoice. | `credit.accounts.open` | Credit & Dues / Customer Credits | Customers; Credit & Dues; Sales / New Billing; Sales; Due Management | Customers profile references plus local Credit balances to account view. | Proposed |
| Customer outstanding | Intention: Compute the authoritative balance of posted unpaid customer invoices and accepted reductions Covers: Sales posted invoices and accepted allocations/credits to open receivable. | `credit.accounts.customer_outstanding` | Credit & Dues / Customer Credits | Customers / Credit & Dues; Sales / Payments & Credit; Dashboard; Reports | Sales posted invoices and accepted allocations/credits to open receivable. | Proposed |
| Customer credit limit | Intention: Expose approved limit and remaining headroom, not a profile-editable balance Covers: Local Credit policy and exposure to read-only badge and eligibility check. | `credit.accounts.customer_credit_limit` | Credit & Dues / Customer Credits | Sales / New Billing; Customers | Local Credit policy and exposure to read-only badge and eligibility check. | Proposed |
| Customer credit status, hold/release control & checkout exposure validation | Intention: Enforce customer credit restrictions and limit checks before permitting new unpaid sales. Covers displaying active/held/restricted status, placing or releasing credit holds, and validating candidate credit bills against remaining headroom. | `credit.accounts.customer_credit_status` | Credit & Dues / Customer Credits | Customers; Sales; Sales / New Billing | Authorized local Credit decision to selection warning and checkout gate. | Proposed |
| Customer due ageing | Intention: Group open customer items by effective due date using a single ageing calculation Covers: Current-branch unpaid bill references and due terms to ageing view. | `credit.accounts.customer_due_ageing` | Credit & Dues / Customer Credits | Customers; Due Management; Reports | Current-branch unpaid bill references and due terms to ageing view. | Proposed |
| Customer statement | Intention: Show original invoices, accepted collections, credits, pending claims and remaining debt separately Covers: Sales source references plus Credit allocations to itemized statement. | `credit.accounts.customer_statement` | Credit & Dues / Customer Credits | Customers; Credit & Dues; Reports | Sales source references plus Credit allocations to itemized statement. | Proposed |
| Credit limit change request, approval workflow & account reconciliation | Intention: Govern customer credit-limit revisions and detect source-to-ledger discrepancies. Covers submitting limit change requests with reason, enforcing Manager/Owner approval, and flagging unmatched Sales invoices or collections for reconciliation. | `credit.accounts.credit_limit_change_request` | Credit & Dues / Customer Credits | Customers / Credit & Dues; Administration; Sales; Cash Handling | Local change request to reviewer queue without changing effective limit. | Proposed |
| Create posted credit sale (source) | Intention: Use Sales' existing unpaid invoice checkout rather than creating a second bill in Credit Covers: Implemented Sales credit-sale flow to future Credit source registration. | `sales.billing.create_credit_bill` | Sales & Billing / New Billing | Sales & Billing / New Billing; Credit & Dues | Implemented Sales credit-sale flow to future Credit source registration. | Implemented |

### 3. Supplier Dues

**Purpose:** Own the supplier-facing payable position, supplier bill schedules and due attention; Purchase owns invoice posting, Suppliers the party record, and Cash the actual payment.

**Display items:** Supplier selector, invoice-wise amount payable, supplier ageing, statement, advances, planned payments, disputed bills, pending/declined supplier confirmations and posted Purchase source links.

**Submodule visibility key:** `credit.supplier_dues` (**Proposed**; 0 hides or disables all local entry points; 1 still requires each canonical function's separate permission and plan checks).

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Supplier dues workspace, bill-wise register, due calendar & payout scheduling | Intention: Manage active-branch supplier payables and payment schedules from posted Purchase invoices. Covers opening supplier payable accounts, viewing the bill-wise due register and calendar (today/upcoming/overdue), and scheduling planned payouts without prematurely reducing debt. | `credit.supplier_dues.open` | Credit & Dues / Supplier Dues | Suppliers / Supplier Credit & Ledger; Purchase; Suppliers; Credit & Dues; Cash Handling | Supplier identity and local Credit payable state to list. | Proposed |
| Supplier outstanding | Intention: Show exactly one invoice-linked payable total after accepted payments and authorized credits Covers: Posted Purchase invoices and Credit allocation results to open liability. | `credit.supplier_dues.supplier_outstanding` | Credit & Dues / Supplier Dues | Suppliers; Purchase; Dashboard; Reports | Posted Purchase invoices and Credit allocation results to open liability. | Proposed |
| Supplier due ageing | Intention: Group outstanding supplier bills into approved date and overdue buckets Covers: Current-branch invoices and accepted due dates to invoice-wise ageing. | `credit.supplier_dues.supplier_due_ageing` | Credit & Dues / Supplier Dues | Suppliers; Purchase; Reports | Current-branch invoices and accepted due dates to invoice-wise ageing. | Proposed |
| Supplier statement | Intention: List posted purchase bills, confirmed disbursements, advances, approved credit notes and balances Covers: Purchase/Cash/Returns source links and Credit allocations to statement. | `credit.supplier_dues.supplier_statement` | Credit & Dues / Supplier Dues | Suppliers; Purchase; Reports | Purchase/Cash/Returns source links and Credit allocations to statement. | Proposed |
| Supplier credit facility limit & unallocated advance tracking | Intention: Track negotiated supplier credit exposure and unapplied advance disbursements. Covers displaying approved supplier credit facility terms and holding confirmed Cash supplier advances separately until allocated to a posted payable invoice. | `credit.supplier_dues.supplier_credit_limit` | Credit & Dues / Supplier Dues | Suppliers; Purchase; Collections & Payments | Approved supplier terms to read-only policy display. | Future |
| Disputed supplier bill hold & collector/direct payment claim status | Intention: Protect contested supplier bills and track pending supplier-owner payment acknowledgements. Covers flagging disputed supplier invoices on hold without altering posted totals and displaying pending, accepted, or declined supplier-owner payment claim status. | `credit.supplier_dues.payment_claim_status` | Credit & Dues / Supplier Dues | Suppliers; Purchase; Adjustments & Recovery; Suppliers / Supplier Connect; Cash Handling | Future authenticated claim status to read-only timeline. | Future |
| Post supplier invoice (source) | Intention: Receive Purchase-owned approved posted invoice reference. Covers: a PO alone creates no liability (Purchase-approved invoice to single Credit payable-origin event). | `purchase.invoices.approve_and_post_invoice` | Purchase / Purchase Invoices | Purchase / Purchase Invoices; Credit & Dues | Purchase-approved invoice to single Credit payable-origin event. | Proposed |
| Supplier payment (owner handoff) | Intention: Initiate Cash Handling disbursement through its own permission gate, not a Credit payment insertion Covers: Payable reference to Cash payment evidence and future Credit allocation. | `cash.payments.make_supplier_payment` | Cash Handling / Payments (provisional) | Cash Handling / Payments; Suppliers; Credit & Dues | Payable reference to Cash payment evidence and future Credit allocation. | Future |

### 4. Collections & Payments

**Purpose:** Own collection intent and allocation of authenticated receipts to debts, including partial and multiple-invoice settlement; Cash/Sales retain source payment posting.

**Display items:** Collect entry point, unpaid invoice selector, amount, tender state, installment schedule, allocation grid, unallocated receipts, invoice-wise remaining balance and payment history.

**Submodule visibility key:** `credit.collections` (**Proposed**; 0 hides or disables all local entry points; 1 still requires each canonical function's separate permission and plan checks).

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Collections workspace, unallocated receipt queue, pending noncash warning & history | Intention: Manage open customer receivables ready for collection and trace allocation history. Covers displaying eligible unpaid receivables, queuing authenticated unallocated receipts, keeping pending UPI/card claims clearly unconfirmed, and viewing allocation audit history. | `credit.collections.open` | Credit & Dues / Collections & Payments | Customers; Sales / Payments & Credit; Cash Handling; Administration; Reports | Credit unpaid accounts to local collection queue. | Proposed |
| Record customer collection request | Intention: Initiate collection against an eligible due and hand payment creation to the owning service Covers: Credit intent to Sales/Cash payment source, then allocation. | `credit.collections.record_customer_collection` | Credit & Dues / Collections & Payments | Customers / Credit & Dues; Sales; Cash Handling | Credit intent to Sales/Cash payment source, then allocation. | Proposed |
| Customer receipt allocation (partial, single & multi-invoice) with overcollection guard | Intention: Apply authenticated customer receipts accurately across one or more posted credit invoices. Covers full, partial, and multi-invoice payment allocation while preserving exact unpaid remainders and blocking negative, duplicate, or excessive allocations. | `credit.collections.allocate_customer_payment` | Credit & Dues / Collections & Payments | Customers; Sales / Payments & Credit; Sales; Cash Handling | Confirmed payment reference and open receivables to Credit allocations. | Proposed |
| Customer advance deposit offset & repayment installment schedule | Intention: Support structured repayment schedules and apply verified customer advance deposits to unpaid bills. Covers scheduling agreed installment plans (without marking promises as paid) and offsetting confirmed advance receipts against eligible receivables once. | `credit.collections.allocate_customer_advance` | Credit & Dues / Collections & Payments | Customers; Reminders & Follow-ups; Sales; Cash Handling | Advance receipt evidence to authorized receivable offset. | Future |
| Settle customer due | Intention: Close a due only after permitted allocations/adjustments establish no remaining amount Covers: Accepted allocation sum and open amount to settled state. | `credit.collections.settle_customer_due` | Credit & Dues / Collections & Payments | Customers / Credit & Dues; Reports | Accepted allocation sum and open amount to settled state. | Proposed |
| Existing cash collection (source) | Intention: Reuse SalesService.collect for confirmed sale-linked cash without a second Credit payment event Covers: Implemented Sales collection to future Credit allocation bridge. | `sales.payments.record_cash_collection` | Sales & Billing / Payments & Credit | Sales & Billing / Payments & Credit; Credit & Dues | Implemented Sales collection to future Credit allocation bridge. | Implemented |
| Existing pending noncash (source) | Intention: Reuse Sales' current pending noncash claim path without reducing the full ledger early Covers: Implemented pending payment intent to later verification. | `sales.payments.record_pending_non_cash` | Sales & Billing / Payments & Credit | Sales & Billing / Payments & Credit; Credit & Dues | Implemented pending payment intent to later verification. | Implemented |
| External payment verification | Intention: Accept credible approved evidence before converting a noncash claim to a confirmed source Covers: Future evidence verification to confirmed payment and eligible Credit allocation. | `sales.payments.verify_external_payment` | Sales & Billing / Payments & Credit | Sales & Billing / Payments & Credit; Cash Handling | Future evidence verification to confirmed payment and eligible Credit allocation. | Future |
| Supplier payment allocation | Intention: Use one Credit-owned supplier invoice allocation after Cash disbursement is verified Covers: Future confirmed disbursement reference to payable allocation once. | `credit.settlements.allocate_supplier_payment` | Credit & Dues / Adjustments & Recovery | Suppliers; Purchase; Cash Handling | Future confirmed disbursement reference to payable allocation once. | Future |

### 5. Due Management

**Purpose:** Own common operational due-date and ageing interpretation, overdue prioritization and payment exception handling; Reports retains long-range analysis.

**Display items:** Due today, upcoming dues, overdue priority, 0–30/31–60/61–90/90+ past-due buckets, customer/supplier filters, disputed states, date extension requests and exceptions.

**Submodule visibility key:** `credit.due_management` (**Proposed**; 0 hides or disables all local entry points; 1 still requires each canonical function's separate permission and plan checks).

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Unified ageing buckets (0–30/31–60/61–90/90+), as-of date control & due filters | Intention: Provide one canonical due-ageing calculation for both customer receivables and supplier payables in the active branch. Covers computing 0–30, 31–60, 61–90, and 90+ past-due buckets for a selected as-of date and filtering by party type, status, and staff. | `credit.due_management.aging_buckets` | Credit & Dues / Due Management | Credit & Dues; Dashboard; Customers; Suppliers; Reports | Customer/supplier unpaid dues and due dates to common ageing. | Proposed |
| Overdue priority queue, today/upcoming due registers & delinquency risk flags | Intention: Prioritize delinquent and upcoming debt obligations for follow-up. Covers ordering overdue debts by age and exposure, separating due-today and upcoming commitments, and flagging repeated broken promises or disputes. | `credit.due_management.overdue_queue` | Credit & Dues / Due Management | Customers; Suppliers; Reminders; Dashboard; Credit & Dues; Purchase; Reminders & Follow-ups | Open due records to attention list without balance change. | Proposed |
| Due date extension request/approval & payment exception queue | Intention: Govern controlled due-term extensions and investigate mismatched payment events. Covers requesting and approving due-date extensions with audit trail (preserving original invoice dates) and queuing mismatched, unverified, or duplicate payment references. | `credit.due_management.due_date_extension_request` | Credit & Dues / Due Management | Customers; Suppliers; Administration; Credit & Dues; Sales; Cash Handling | Current date, reason and actor to pending approval. | Proposed |

### 6. Reminders & Follow-ups

**Purpose:** Manage debt-specific communications, promises, next actions and staff follow-up without duplicating Customer consent or automatically sending external messages.

**Display items:** Customer/supplier reminder queues, approved text preview, WhatsApp share, consent status, contact outcomes, payment promises, next follow-up, collector assignment, disputes and suppression.

**Submodule visibility key:** `credit.follow_up` (**Proposed**; 0 hides or disables all local entry points; 1 still requires each canonical function's separate permission and plan checks).

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Customer due reminder workspace, templates, consent suppression & manual WhatsApp share | Intention: Prepare and share consent-compliant customer payment reminders for the active branch. Covers opening the follow-up queue, rendering due templates, suppressing notices for settled/opted-out/disputed accounts, and launching user-reviewed WhatsApp share drafts. | `credit.follow_up.customer_due_reminder` | Credit & Dues / Reminders & Follow-ups | Customers; Suppliers; Credit & Dues; Customers / Credit & Dues; Communication & Engagement; Administration | Credit due reason plus Customer consent to message draft. | Proposed |
| Supplier due reminder | Intention: Prepare supplier payable or confirmation reminder with verified local contact Covers: Credit payable schedule and Suppliers contact to message draft. | `credit.follow_up.supplier_due_reminder` | Credit & Dues / Reminders & Follow-ups | Suppliers; Purchase | Credit payable schedule and Suppliers contact to message draft. | Proposed |
| Payment promise capture, call/visit outcome log, next follow-up & collector assignment | Intention: Track debt collection follow-up interactions and staff assignments without altering ledger balances. Covers recording promised payment dates/amounts, logging call/visit outcomes, scheduling next follow-up tasks, and assigning eligible active-branch collectors. | `credit.follow_up.record_payment_promise` | Credit & Dues / Reminders & Follow-ups | Customers; Due Management; Suppliers; Employees; Credit & Dues; Administration | User-recorded contact outcome to future due task. | Proposed |
| Dispute customer due | Intention: Record contested outstanding with a Sales/Returns source and send for adjustment review Covers: Customer disagreement and evidence to Credit dispute workflow. | `credit.follow_up.dispute_customer_due` | Credit & Dues / Reminders & Follow-ups | Customers / Credit & Dues; Adjustments & Recovery | Customer disagreement and evidence to Credit dispute workflow. | Proposed |
| Automatic reminders | Intention: Future authorized scheduled reminders may use approved transport while local state remains authoritative Covers: Later provider/scheduler and consent policy to outbound queue. | `credit.follow_up.automatic_reminders` | Credit & Dues / Reminders & Follow-ups | Customers; Suppliers; Administration | Later provider/scheduler and consent policy to outbound queue. | Future |
| Customer communication consent (owner) | Intention: Reuse Customers' independent purpose/channel consent and opt-out decision Covers: Customers-owned consent status to Credit reminder eligibility; runtime key unverified. | `customers.communication_engagement.record_communication_consent` | Customers / Communication & Engagement | Customers / Communication & Engagement; Credit & Dues | Customers-owned consent status to Credit reminder eligibility; runtime key unverified. | Proposed |

### 7. Adjustments & Recovery

**Purpose:** Own exceptional authorized offsets, supplier payment acknowledgement, write-offs, waivers, disputes, allocation reversals and recovery without taking over Returns or actual payment execution.

**Display items:** Pending supplier receipt claims; accept/decline status; disputed amounts; waiver/write-off requests and approvals; return-credit offsets; recovered debts; full audit and reversal history.

**Submodule visibility key:** `credit.settlements` (**Proposed**; 0 hides or disables all local entry points; 1 still requires each canonical function's separate permission and plan checks).

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Adjustments workspace, dispute hold, manual adjustment request, idempotency & timeline | Intention: Govern exceptional debt adjustments, disputed balance holds, and recovery audit trails. Covers isolating contested amounts on hold, submitting manual adjustment requests for independent review, preventing duplicate source adjustments, and displaying the full recovery case chronology. | `credit.settlements.open` | Credit & Dues / Adjustments & Recovery | Administration; Customers; Suppliers; Due Management; Credit & Dues; Sales; Returns; Purchase; Cash Handling; Reports | Current-branch cases and effective policy to review queue. | Proposed |
| Supplier payment claim register, owner accept/decline & single-allocation guard | Intention: Track direct or collection-person supplier payment claims and enforce once-only payable allocation. Covers registering pending payment claims, recording authenticated supplier-owner accept/decline outcomes, and preventing duplicate supplier payable allocations. | `credit.settlements.supplier_owner_payment_acceptance` | Credit & Dues / Adjustments & Recovery | Suppliers / Supplier Credit & Ledger; Supplier Connect; Cash Handling; Suppliers; Purchase | Future owner identity and claim to accepted or declined decision; no self-confirmed paid amount. | Future |
| Waiver & bad-debt write-off request/approval, allocation reversal & bad-debt recovery | Intention: Control formal debt waivers, bad-debt write-offs, allocation corrections, and subsequent recoveries. Covers requesting and approving customer waivers or write-offs (preserving original invoice facts), reversing misallocated receipts via compensating entries, and recording recovered written-off debts. | `credit.settlements.approve_write_off` | Credit & Dues / Adjustments & Recovery | Customers; Administration; Reports; Collections & Payments; Cash Handling | Manager/owner policy to controlled Credit adjustment. | Future |
| Customer & supplier return credit-note balance offset | Intention: Apply approved Returns credit notes once against open customer receivables or supplier payables without fabricating cash refunds. Covers consuming authorized customer sale-return credits and supplier purchase-return credit notes as idempotent ledger reductions. | `credit.settlements.customer_return_credit_adjustment` | Credit & Dues / Adjustments & Recovery | Returns & Refunds; Sales; Customers; Purchase; Suppliers | Returns-approved credit reference to Credit receivable offset. | Future |
| Return credit handoff (owner) | Intention: Use the Returns-approved credit balance adjustment source, not a Credit-created refund Covers: Authorized sale return credit to Credit adjustment eligibility. | `returns.refunds.credit_balance_adjustment_handoff` | Returns & Refunds / Refund Management | Returns & Refunds / Refund Management; Credit & Dues | Authorized sale return credit to Credit adjustment eligibility. | Future |
| Supplier return credit-note handoff (owner) | Intention: Link a supplier credit-note source owned by Returns. Covers: confirm provisional key before runtime use (Approved supplier credit-note reference to Credit offset once). | `returns.damaged_items.supplier_credit_adjustment` | Returns & Refunds / Damaged & Rejected Items (provisional) | Returns & Refunds / Supplier Returns (provisional); Credit & Dues | Approved supplier credit-note reference to Credit offset once. | Future |

### Shared ownership interpretation

- All `credit.*` functional rows above are **Proposed** or **Future**, not implemented. The three Sales-owned Implemented rows indicate only reusable source behavior. Payment pending/confirmed labels must remain distinct.
- `credit.accounts` serves customer credit accounts. `credit.supplier_dues` is the independent supplier section. Earlier peer documents provisionally use `credit.supplier_dues.*`; this document instead proposes the equivalent `credit.supplier_dues.*` keys to keep seven submodules separately gated. These alternatives are not concurrently valid canonical keys; reconcile peers before final catalog approval.
- Customer collections use `credit.collections.*`, whereas supplier allocation and supplier-owner acceptance use `credit.settlements.*`, even when navigated from the Collections or Supplier Dues tabs.
- Supplier claims paid directly or via a collection person must remain **pending** until authenticated supplier-owner accept/decline, and **declined** on rejection. Owner acceptance is not by itself proof of Cash disbursement under an unapproved payment contract.
- The same Credit functions can be displayed in Customers, Suppliers, Sales, Purchase, Branches, Dashboard and Reports, provided all owner gates pass. These modules do not compute independent debt balances or create consumer-specific duplicates.

## C. Cross-Module Dependency Matrix

**Counting convention:** each matrix row represents one distinct canonical function dependency (which may have multiple consumers), not a second function implementation. **Total dependency entries: 37.**

| Canonical Feature Key | Function Owner | Consumers | Expected Interaction |
| --- | --- | --- | --- |
| `credit.overview.total_receivables` | Credit & Dues / Overview | Dashboard; Reports & Analytics | Consume branch-scoped Credit total; no second receivable calculation. |
| `credit.overview.total_payables` | Credit & Dues / Overview | Dashboard; Suppliers; Purchase | Consume a single branch-scoped payable total. |
| `credit.overview.pending_acknowledgements` | Credit & Dues / Overview | Suppliers; Cash Handling | Show unverified claims only as pending review. |
| `credit.accounts.customer_outstanding` | Credit & Dues / Customer Credits | Customers / Credit & Dues; Sales / Payments & Credit; Dashboard; Returns | Use one authoritative open receivable balance. |
| `credit.accounts.customer_credit_limit` | Credit & Dues / Customer Credits | Sales / New Billing; Customers | Check local policy before permitting new unpaid bill. |
| `credit.accounts.customer_credit_status` | Credit & Dues / Customer Credits | Sales / New Billing; Customers | Honor credit hold and restricted state. Fail closed when credit entitlement is missing. |
| `credit.accounts.customer_due_ageing` | Credit & Dues / Customer Credits | Customers; Reports; Due Management | Display same customer ageing with agreed as-of policy. |
| `credit.accounts.customer_statement` | Credit & Dues / Customer Credits | Customers; Reports | Read Credit-owned invoice-linked statement. |
| `credit.accounts.credit_limit_change_request` | Credit & Dues / Customer Credits | Customers; Administration | Request approval; no direct policy change. |
| `credit.accounts.open` | Credit & Dues / Customer Credits | Sales / New Billing | Recognize a posted Sales invoice exactly once. |
| `credit.supplier_dues.supplier_outstanding` | Credit & Dues / Supplier Dues | Suppliers; Purchase; Dashboard; Reports | Read one approved supplier payable balance; provisional old account keys must not duplicate it. |
| `credit.supplier_dues.supplier_due_ageing` | Credit & Dues / Supplier Dues | Suppliers; Purchase; Reports | Read supplier invoice ageing from Credit, not Supplier-ledger copy. |
| `credit.supplier_dues.supplier_statement` | Credit & Dues / Supplier Dues | Suppliers; Purchase; Reports | View original bill, credit and Cash allocation references. |
| `credit.supplier_dues.supplier_credit_limit` | Credit & Dues / Supplier Dues | Suppliers; Purchase | Track unallocated supplier advances separately. |
| `credit.supplier_dues.payment_claim_status` | Credit & Dues / Supplier Dues | Suppliers; Cash Handling | Display pending/accepted/declined supplier claims. |
| `credit.collections.record_customer_collection` | Credit & Dues / Collections & Payments | Customers; Sales / Payments & Credit; Cash Handling | Initiate Credit collection without duplicate physical payment insertion. |
| `credit.collections.allocate_customer_payment` | Credit & Dues / Collections & Payments | Customers; Sales; Cash Handling | Allocate authenticated receipt exactly once. Distribute verified receipt without exceeding source amount. |
| `credit.collections.settle_customer_due` | Credit & Dues / Collections & Payments | Customers; Reports | Close due only after accepted balance reductions. |
| `credit.settlements.allocate_supplier_payment` | Credit & Dues / Adjustments & Recovery | Suppliers; Purchase; Cash Handling | Allocate a confirmed supplier payment once to liability. |
| `credit.due_management.aging_buckets` | Credit & Dues / Due Management | Customers; Suppliers; Reports; Dashboard | Share operational ageing rule. |
| `credit.due_management.overdue_queue` | Credit & Dues / Due Management | Customers; Suppliers; Reminders | Drive attention list; no financial write. |
| `credit.follow_up.customer_due_reminder` | Credit & Dues / Reminders & Follow-ups | Customers / Credit & Dues; Communication & Engagement | Honor consent and Credit source amounts. |
| `credit.follow_up.supplier_due_reminder` | Credit & Dues / Reminders & Follow-ups | Suppliers; Purchase | Prepare supplier notice from Credit due context. |
| `credit.follow_up.record_payment_promise` | Credit & Dues / Reminders & Follow-ups | Customers; Suppliers; Due Management | Store promise without reducing balance. |
| `credit.follow_up.dispute_customer_due` | Credit & Dues / Reminders & Follow-ups | Customers / Feedback & Insights; Returns | Raise reviewed dispute; do not edit invoice. |
| `credit.settlements.supplier_owner_payment_acceptance` | Credit & Dues / Adjustments & Recovery | Suppliers / Supplier Connect; Cash Handling | Owner accepts/declines claimed receipt; no auto-settlement. |
| `credit.settlements.customer_return_credit_adjustment` | Credit & Dues / Adjustments & Recovery | Returns & Refunds; Customers; Sales; Suppliers; Purchase | Apply approved customer return credit once. Apply approved supplier return credit once. |
| `credit.settlements.approve_write_off` | Credit & Dues / Adjustments & Recovery | Administration; Reports | Require reviewer authorization and preserve recovery history. |
| `sales.billing.create_credit_bill` | Sales & Billing / New Billing | Credit & Dues; Customers | Sales posts single unpaid invoice; Credit consumes source. |
| `sales.payments.record_cash_collection` | Sales & Billing / Payments & Credit | Credit & Dues; Cash Handling | Sales has sale-linked confirmed cash path; Credit reuses its event. |
| `sales.payments.record_pending_non_cash` | Sales & Billing / Payments & Credit | Credit & Dues; Cash Handling | Sales noncash claim remains pending until verified. |
| `purchase.invoices.approve_and_post_invoice` | Purchase / Purchase Invoices | Credit & Dues; Suppliers | Purchase posts once; Credit originates payable reference. |
| `cash.payments.make_supplier_payment` | Cash Handling / Payments (provisional) | Credit & Dues; Suppliers; Purchase | Cash owns disbursement and evidence (future). |
| `returns.refunds.credit_balance_adjustment_handoff` | Returns & Refunds / Refund Management | Credit & Dues; Customers; Sales | Returns authorizes credit-sale reversal; Credit offsets once. |
| `returns.damaged_items.supplier_credit_adjustment` | Returns & Refunds / Damaged & Rejected Items (provisional) | Credit & Dues; Purchase; Suppliers | Provisional Returns key for supplier credit note must be confirmed. |
| `customers.communication_engagement.record_communication_consent` | Customers / Communication & Engagement | Credit & Dues; Customers | Customers owns channel consent; Credit honors it. |
| `admin.access_security.function_permission_policy` | Administration / Access & Security | Credit & Dues; all modules | Administration manages policy; Credit validates each action. |

### Integration rules by originating business event

1. **Sales → Credit:** Sales alone posts an unpaid credit bill. Credit consumes its posted invoice source once; held bills are excluded; its customer credit eligibility must be checked once the policy service exists.
2. **Purchase → Credit:** a PO or receipt alone never creates a supplier payable. Purchase posts the approved supplier invoice, which becomes one Credit payable source; Credit alone manages its ageing and outstanding.
3. **Sales/Cash → Credit:** source owner records actual confirmed cash or pending noncash intent. Credit may allocate only authenticated confirmation and must never post the same incoming/outgoing payment a second time.
4. **Supplier collection-person/direct claim:** pending claim → authenticated supplier owner accept/decline → separate Cash-evidence confirmation → one Credit payable allocation. Rejection is recorded as declined; unverified states never settle.
5. **Returns → Credit:** approved customer or supplier credit note becomes one permitted Credit offset. Returns owns original approval; Cash owns any actual refund; no duplicate refunds, stock movements or credit adjustments.
6. **Customers/Suppliers → Credit:** party masters provide identity/terms and permitted contact; they never write Credit ledger totals. Customer consent is checked before debt communications.
7. **Dashboard/Reports/Branches/Administration:** Dashboard shows allowed active-branch indicators, Reports computes detailed authorized analysis, Branches shows only active-branch context, Administration distributes local effective security/catalog and diagnostics. None becomes a separate debt owner.

## D. Functional Acceptance Criteria

1. **Active-branch scope:** all seven views, balances, statements, follow-up tasks, supplier claims and cross-module links reject a foreign `branch_id`; no cross-branch financial comparison appears in POS.
2. **Visibility and security:** 0 in module, submodule or canonical function disables all visual and indirect actions everywhere. A direct function call rechecks local role, device, plan, branch and approval; 1 alone never grants access.
3. **Single source for obligations:** only an eligible posted Sales credit bill or posted Purchase invoice originates a receivable/payable once. PO, held sale and unapproved return must create no obligation.
4. **Payment truth:** existing confirmed sale cash differs from pending noncash, supplier claim or promised installment; pending/declined claims never reduce dues. The Cash/Sales source is never duplicated in Credit.
5. **Allocations:** partial receipts leave exact remaining due; multi-invoice allocations cannot exceed any invoice balance or the source payment. Advances remain unallocated until approved; replays must not double-apply.
6. **Ageing:** account statement, supplier due register, Dashboard, Due Management and Reports consume the same accepted due terms and ageing method; 0–30, 31–60, 61–90 and 90+ buckets are reproducible for a chosen as-of date.
7. **Supplier acceptance:** authenticated supplier owner accept/decline determines claim outcome; declined claims remain declined; approval must not bypass the distinct Cash payment/evidence validation.
8. **Recovery integrity:** waiver, write-off, dispute, return credit and reversal require authorized actor, source references, reason and non-destructive audit. A written-off debt recovered later is not a new invoice.
9. **Communication safeguards:** consent, opt-out and dispute state gate customer reminders; WhatsApp is user-reviewed manual share unless a separate automated provider workflow is approved.
10. **Offline-first reliability:** all ordinary approved local operations remain available while hosting is offline; later scoped sync replays do not double-post balances, and sync state is not an authorization bypass.
11. **Documentation-only scope:** this approval does not permit modifying Dart, SQLite/hosting schema, API, config, metadata, other functional documents or any folder other than the newly approved `credit_dues/`.

## E. Open Decisions / Conflicts / Needs Verification

**Unresolved items: 16.** Every item below is **Needs Verification**, not implemented fact or permission to change another file.

| ID / Topic | Status / Resolution needed |
| --- | --- |
| NV-01 — Module registration | **Needs Verification.** The approved `credit_dues/` folder is a documentation-only addition. The 15 bundled module JSON assets do not include Credit & Dues and no local synchronized Credit module was verified. |
| NV-02 — Folder versus key | **Needs Verification.** Peer documents provisionally use `credit.*` whereas the approved folder is `credit_dues/`; confirm actual module ID/namespace before runtime configuration, without automatically introducing aliases. |
| NV-03 — Supplier aliases | **Needs Verification.** Other module documents provisionally call `credit.supplier_dues.supplier_outstanding`, `.supplier_due_ageing`, `.supplier_statement`, `.supplier_credit_limit` and `.supplier_advances`. This proposal reserves independent `credit.supplier_dues.*` keys so the seven submodules have independent visibility. Reconcile older references before enabling a single canonical set; never register both. |
| NV-04 — Split ownership | **Needs Verification.** Peers use `credit.collections.*` for customer collections and `credit.settlements.*` for supplier allocation/owner acceptance. Final cross-tab gates and approval policy need verification; consumers must not create alias keys. |
| NV-05 — Sales integration | **Needs Verification.** Existing SalesService posts credit bills and sale-linked payments, but an authoritative Credit account ledger, cross-invoice allocation and credit-exposure enforcement were not found. |
| NV-06 — Cash service | **Needs Verification.** `lib/features/cash/` contains only a placeholder. Cash payment execution, drawer reconciliation, evidence policy and proposed `cash.payments.*` keys are not verified as implemented. |
| NV-07 — Purchase and Returns | **Needs Verification.** Purchase and Returns have expectation documents but no implemented owning transaction services. Supplier invoice, supplier return credit note and `returns.damaged_items.supplier_credit_adjustment` need owner confirmation. |
| NV-08 — Supplier-owner identity | **Needs Verification.** Direct/collection-person supplier payment acceptance requires authenticated supplier-owner authority and reliable acceptance/decline evidence; the final offline-safe approval contract remains undefined. |
| NV-09 — Credit policy | **Needs Verification.** Approved limit defaults, role matrix, supplier credit limits, override powers, late fees, grace days, installment terms and waivers need explicit rules. |
| NV-10 — Ageing policy | **Needs Verification.** Due-date timezone, bucket endpoints, holidays, as-of calculation, disputed balance treatment and past-due policy require formal acceptance. |
| NV-11 — Advances and adjustments | **Needs Verification.** Advance receipt ownership, allocation priorities, refunds, write-off accounting and legally appropriate debt treatment require separate approval. |
| NV-12 — Messaging | **Needs Verification.** WhatsApp/SMS gateway, consent and opt-out proof, automatic reminders, template approvals, delivery status and background execution are not authorized or implemented. |
| NV-13 — Feature gates | **Needs Verification.** No live Credit function keys, plan entitlements or per-function effective permission matrix was verified; a proposed key is not proof of an enabled runtime feature. |
| NV-14 — Sync conflicts | **Needs Verification.** Credit-specific replay identity, local financial conflict resolution, parallel device payments and externally initiated owner acknowledgements need design review. |
| NV-15 — Missing peer documents | **Needs Verification.** 10 other Functional Expectation files exist. Cash Handling, Dashboard, Expenses, Reports & Analytics, and Assets & Maintenance lacked files in the inspected tree; full verbatim module conversation transcripts were not available. |
| NV-16 — Other provisional references | **Needs Verification.** Peer docs contain uncertain keys including `returns.damaged_items.supplier_credit_adjustment`, `sales.billing.post_bill` and some Customers lookup references. Confirm against owning modules before catalog publication. |

## F. Source References

### Repository rules, infrastructure and code inspected (read-only)

- [`.ai/AGENT_RULES.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/AGENT_RULES.md)
- [`.ai/PROJECT_CONTEXT.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/PROJECT_CONTEXT.md)
- [`lib/core/common/app_data_provider.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/app_data_provider.dart)
- [`lib/core/common/sync_engine.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/sync_engine.dart)
- [`lib/core/common/sub_module_template_view.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/sub_module_template_view.dart)
- [`lib/core/common/whatsapp_share.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/whatsapp_share.dart)
- [`lib/core/system_sync/system_sync.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/system_sync/system_sync.dart)
- [`lib/core/database/app_database.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/app_database.dart)
- [`lib/app.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/app.dart)
- [`lib/features/sales/sales_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_service.dart)
- [`lib/features/sales/sales_payments_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_payments_page.dart)
- [`lib/features/administration/data_import_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/data_import_service.dart)

### Existing related Functional Expectation documents inspected (read-only)

- [`lib/features/administration/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/Functional%20Expectation.md)
- [`lib/features/branches/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/branches/Functional%20Expectation.md)
- [`lib/features/customers/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/customers/Functional%20Expectation.md)
- [`lib/features/employees/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/employees/Functional%20Expectation.md)
- [`lib/features/inventory/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/Functional%20Expectation.md)
- [`lib/features/orders/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/Functional%20Expectation.md)
- [`lib/features/purchase/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/purchase/Functional%20Expectation.md)
- [`lib/features/returns/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/returns/Functional%20Expectation.md)
- [`lib/features/sales/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/Functional%20Expectation.md)
- [`lib/features/suppliers/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/suppliers/Functional%20Expectation.md)

### Related project conversation topics (URLs not independently verified)

- **Credit & Dues Module Development — 21 November 2026, this conversation:** proposed seven submodules, nonduplication policy, active-branch offline-first financial responsibility and explicit approval of `credit_dues/` plus this single document.
- **Supplier credit payment/direct or collection-person confirmation — 20 November 2026:** supplier owner accept/decline requirement; proposed authenticated approval must not bypass Cash evidence.
- **Sales & Billing; Purchase; Customers; Suppliers; Cash Handling; Returns & Refunds; Orders & Tables; Inventory & Stock; Dashboard; Reports & Analytics; Employees; Expenses; Assets & Maintenance; Branches; Administration — October–November 2026:** module ownership, boundaries, feature visibility and architecture. Only the 10 available peer Functional Expectation files and summarized accessible discussion context were cross-referenced; unavailable verbatim transcripts/direct URLs are **Needs Verification**, not fabricated sources.
- **Older KALLAH architecture discussions — October 2026:** accepted separation of purchase order, stock receipt, posted invoice, payment settlement and return events; earlier unrelated repositories are historical reference only, not proof of current implementation.

### Reconciled counts and verification scope

| Measure | Count |
| --- | ---: |
| Proposed Credit & Dues submodules | 7 |
| Implemented Credit & Dues submodules | 0 |
| Functional table rows (all owners) | 46 |
| Unique canonical feature keys in these tables | 46 |
| Credit-owned Proposed/Future functions | 37 |
| Verified Implemented Credit-owned functions | 0 |
| Implemented external-owner functions reused | 3 |
| Cross-module dependency matrix rows | 37 |
| Open Needs Verification items | 16 |
| Existing related expectation documents read | 10 |

**Change boundary:** only this `Functional Expectation.md` and its explicitly approved containing folder may be created. No other files, code, database, API, metadata, feature catalog, plan/role config or runtime behavior is changed.
