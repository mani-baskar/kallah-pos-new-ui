# KALLAH POS — Returns & Refunds Module Functional Expectation

> **Repository:** `mani-baskar/App_Kallah_POS`  
> **Branch:** `v1.0.1`  
> **Document path:** `lib/features/returns/Functional Expectation.md`  
> **Document type:** Documentation-only functional specification; no business code, schema, API or feature configuration changes are authorized by this file.  
> **Verification baseline:** Repository `v1.0.1` inspected on 21 November 2026; direct Returns module folder contains `.gitkeep` only.

## A. Module Overview

**Module name:** Returns & Refunds. **Actual Flutter folder:** `lib/features/returns/`. **Existing module ID and proposed canonical namespace:** `returns` (the bundled `Returns & Refunds.json` has `id: "returns"`). **Total submodules: 7.** **Implemented Returns submodules: 0.** The seven sections below are proposed business submodules from the current conversation; no Returns-specific page, service, or functional workflow was found on the inspected branch.

**Purpose:** Manage post-sale product return requests, original-invoice-linked reversals, actual refund entitlement and settlement tracking, exchanges, inspection/disposition, exceptions and disputes, and auditable history. The domain coordinates existing owner functions instead of duplicating Sales invoices, Inventory movements, Cash payments, Credit balances, Supplier/Purchase records, Dashboard KPIs, or Reports analytics.

**Existing baseline:** The active module is represented by an enabled bundled metadata asset, and the shared app shell/provider support module visibility and navigation. Bundled asset `status: enable` is seed metadata, **not proof** of an enabled activated-device SQLite module, deployed submodule feature keys, approved permissions, or a working Returns page. No Returns-specific Dart implementation currently exists in `lib/features/returns/`; existing module navigation and shared local SQLite/sync facilities are not counted as implemented return functionality.

| Order | Proposed submodule | Visibility key | Existing Returns page/service | Status |
| --- | --- | --- | --- | --- |
| 01 | Overview | `returns.overview` | None; folder placeholder only | Proposed |
| 02 | Sales Returns | `returns.sales_returns` | None; folder placeholder only | Proposed |
| 03 | Refund Management | `returns.refunds` | None; folder placeholder only | Proposed |
| 04 | Product Exchange | `returns.exchanges` | None; folder placeholder only | Proposed |
| 05 | Damaged & Rejected Items | `returns.damaged_items` | None; folder placeholder only | Proposed |
| 06 | Approvals & Disputes | `returns.approvals_disputes` | None; folder placeholder only | Proposed |
| 07 | Return History & Reports | `returns.history` | None; folder placeholder only | Proposed |

### Status definitions and verification limitations

- **Implemented:** an operation exists in inspected current-branch Dart code. No row below is labeled Implemented because this domain currently has no Returns-specific operational page/service.
- **Proposed:** expected behavior identified for a later separately approved implementation; the described action does not yet exist as an operational Returns function.
- **Future:** depends on unimplemented settlement, shared contract, supplier-return, processor or external integration decisions. It is not available now.
- **Needs Verification:** an unresolved fact or compatibility question; it is never silently interpreted as implemented or approved.

### Mandatory visibility and access contract

1. **Module (`returns`):** The activated device's effective local SQLite module configuration (`app_modules` in current code; called `modules` in product discussions) controls entry visibility: `0 = Hide`, `1 = Show`. Bundled JSON is initial metadata only. A hidden module must not appear in menus, shortcuts, navigation, or deep links.
2. **Submodule (`returns.<submodule>`):** The local feature configuration (`app_features` in current code; called `features` in product discussions) should control each tab/panel and every entry into it. `0 = Hide`, `1 = Show`, subject to separate actor, device, role, plan and current-branch authorization. The proposed seven submodule keys have **not** been verified in the synced feature catalog.
3. **Function (`returns.<submodule>.<function>`):** Each row gives one proposed canonical owner key, with lowercase snake_case segments. `0` must hide or disable **all** related buttons, menus, options, context actions, charts, shortcuts, swipe actions, export controls, and cross-module entry points, not merely the tab.
4. **Direct invocation:** Every operation must independently re-evaluate module, submodule and function gates; actor/role/device/plan permissions; source document state; and authorized active `branch_id`. Denied invocations perform no partial writes and show a suitable access restriction or plan-upgrade explanation. A visible UI does not grant execution permission.
5. **Single owner:** If Sales, Orders, Customers, Suppliers or another module displays or invokes a Returns function, it uses the **same `returns.*` key**. Do not register duplicate consumer keys for the same business function. Conversely, Inventory stock posting, Cash disbursement, Credit settlement, Sales invoice creation and generic Admin permissions retain their existing owner keys.
6. **Namespace reconciliation:** `returns` is verified as the module ID; proposed function keys are not proof of server-issued canonical catalog codes. If a previously documented provisional key differs, reconcile it before publishing feature configuration, and never create silent aliases.

### Operating boundaries and transaction invariants

- **Strict local-first:** All product eligibility, authorization, return valuation, refund entitlement, decision, history, and operational processing must use the activated device's local encrypted SQLite. Hosting is for backup, authorized synchronization and centrally managed configuration distribution, not live remote business calculation or approval.
- **Strict single-branch POS:** Resolve the device's active authorized `branch_id` locally and enforce it on every operational read, mutation, invoice/source join, search, customer view, report and sync event. Never display or import any other branch's sales, returns, people, stock or finances. Inter-branch stock transfer is a separate narrowly authorized Branches-owned flow, not cross-branch Returns access.
- **Return request is not a refund or stock event:** A request may be submitted, inspected and approved without a customer payout or sellable inventory increase. Only a separately authorized owner-confirmed action changes money, due balances or stock.
- **Posted Sales documents remain immutable:** Maintain a source-linked correction/credit note or replacement reference; never edit historical sale totals in place to conceal the reversal.
- **One stock engine:** Accepted, physically inspected sellable sale returns post via Inventory; supplier return stock leaves only on documented dispatch. Non-sellable goods must not be made available for sale.
- **One settlement source:** An initiated UPI/card or manual-refund claim is pending until verified; a confirmed payout may not be created twice. Cash drawer entries and shift reconciliation belong to Cash Handling. Unpaid credit-bill reversals affect Credit & Dues only through its approved ledger.
- **Offline concurrency:** Local work must be durable, retry-safe and idempotent; shared sync may reveal conflicts that require resolution. Cross-device duplicate prevention needs a finalized synchronization/coordination contract and cannot be promised as already functioning while disconnected.
- **Privacy and audit:** Attribute actors, timestamps, reasons, approvals and corrections without exposing sensitive auth/device secrets or another branch's history. The UI should reuse the project's existing shared theme, navigation, receipt and data provider patterns, not add new folders by implication.

## B. Submodule Functional Tables

**Table interpretation:** `Function Owner` identifies the primary owner rather than where a shortcut is shown. `Used / Displayed In` enumerates allowed consumer surfaces, not an implementation claim. All specified keys and submodule controls remain proposed until catalog approval and code verification.

### 1. Overview

**Purpose:** Provide an active-branch summary and navigation into the Returns & Refunds lifecycle without replacing Dashboard KPIs or Reports & Analytics.

**Displayed items:** Return requests today, approved returns, pending approvals, pending refunds, refunded value, exchange count, exception alerts, recent cases, search and quick actions.

**Submodule visibility key:** `returns.overview`. **Current Return-specific screen/service:** None (folder placeholder). **Status:** Proposed; some functions have Future integration dependencies.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Returns overview workspace, pending approvals, exchange count, search & quick actions | Intention: Provide the active-branch Returns & Refunds landing summary, case search, and role-filtered shortcuts. Covers opening Overview, displaying pending approval and exchange counts, listing recent return cases, searching by receipt/return/customer/product, showing branch sync status, and navigating to permitted tabs. | `returns.overview.open` | Returns & Refunds / Overview | Returns; Home; Dashboard; Administration; Sales; Reports; Customers; Orders | Activated branch plus effective module/function access -> local Returns snapshot -> UI. | Proposed |
| Today return count | Intention: Count current-day branch return cases separately from approved and completed cases Covers: Local return lifecycle records and approved business timezone -> distinct case count. | `returns.overview.today_return_count` | Returns & Refunds / Overview | Returns; Dashboard | Local return lifecycle records and approved business timezone -> distinct case count. | Proposed |
| Approved return value | Intention: Summarize approved return value without equating a request or approval with paid refunds Covers: Approved return line adjustments -> bounded summary; money paid remains Refunds-owned. | `returns.overview.approved_return_value` | Returns & Refunds / Overview | Returns; Reports | Approved return line adjustments -> bounded summary; money paid remains Refunds-owned. | Proposed |
| Outstanding refund count and amount | Intention: Show authorized but unsettled refunds separately from completed disbursements Covers: Refund status and confirmed Cash/processor evidence -> pending summary. | `returns.overview.pending_refund_summary` | Returns & Refunds / Overview | Returns; Cash Handling; Dashboard | Refund status and confirmed Cash/processor evidence -> pending summary. | Proposed |

### 2. Sales Returns

**Purpose:** Register and authorize full or partial customer returns against posted Sales invoices while preserving the immutable original bill and avoiding duplicate reversal.

**Displayed items:** Receipt lookup, item lines and quantities, eligible balance, reason, evidence, return type, tax/discount adjustments, draft/request state, credit-note reference and receipt.

**Submodule visibility key:** `returns.sales_returns`. **Current Return-specific screen/service:** None (folder placeholder). **Status:** Proposed; some functions have Future integration dependencies.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Sale return intake, original posted invoice lookup & active-branch eligibility check | Intention: Start a customer return linked to a verified posted Sales invoice from the active branch. Covers opening the return form from Returns or Bill/Order History, searching by invoice number/barcode/reference, and rejecting unposted drafts or foreign-branch bills. | `returns.sales_returns.lookup_original_invoice` | Returns & Refunds / Sales Returns | Returns; Sales Bill History; Orders History; Sales; Orders; Administration | Sales-owned posted bill and line lookup -> eligible return selection. | Proposed |
| Full/partial line return selection, window & excess-quantity guard, and original tax/discount valuation | Intention: Calculate accurate return entitlements from original invoice snapshots while preventing over-returns. Covers selecting full or partial/fractional line quantities, enforcing return-window policy and cumulative sold-quantity caps, and computing return value from original billed price, discount, and tax allocations. | `returns.sales_returns.calculate_return_value` | Returns & Refunds / Sales Returns | Returns; Sales; Inventory; Administration; SyncEngine; Reports | Saved original invoice pricing, discounts and tax facts -> proposed amount adjustment. | Proposed |
| Return reason & condition capture, idempotent request submission, inspection handoff & slip | Intention: Submit a traceable return request for physical inspection and approval without prematurely moving stock or cash. Covers capturing mandatory return reasons and item condition/evidence, saving replay-safe drafts/requests, routing to Approvals and Damaged/Inspection queues, and printing a request acknowledgment slip. | `returns.sales_returns.submit_return_request` | Returns & Refunds / Sales Returns | Returns; Reports; Damaged & Rejected Items; Inventory; Customers; Sales; Approvals & Disputes; SyncEngine | Validated items and evidence -> locally durable return state -> approval queue. | Proposed |
| Post approved sale reversal once, issue linked credit note & handle no-receipt exceptions | Intention: Finalize approved sale return reversals and issue immutable credit-note documents without rewriting original invoices. Covers once-only reversal posting, generating linked sales credit notes, and governing manager-approved no-receipt return exceptions under strict caps. | `returns.sales_returns.post_sale_return` | Returns & Refunds / Sales Returns | Returns; Administration; Customers; Sales; Inventory; Credit & Dues; Reports | Approved lines -> immutable reversal record -> authorized owner-module stock/credit effects. | Future |

### 3. Refund Management

**Purpose:** Authorize, execute or hand off refunds against approved return entitlements and distinguish refund intent from confirmed money movement.

**Displayed items:** Refund entitlement, original tender, method, partial/split amount, status, payment evidence, receipt, exception warnings and settlement timeline.

**Submodule visibility key:** `returns.refunds`. **Current Return-specific screen/service:** None (folder placeholder). **Status:** Proposed; some functions have Future integration dependencies.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Refund workspace, refundable entitlement cap, original tender context & partial/method selection | Intention: Determine valid refund entitlements and permitted payout methods while blocking duplicate or excess refunds. Covers listing refund cases, computing remaining refundable balance after exchanges/fees/prior payouts, inspecting original sale tenders, selecting permitted refund methods, and supporting partial refunds. | `returns.refunds.calculate_refundable_balance` | Returns & Refunds / Refund Management | Returns; Cash Handling; Credit & Dues; Sales; Sales Payments; Administration; SyncEngine | Approved net return value minus confirmed or reserved refund allocations -> available amount. | Proposed |
| Execute refund settlement (Cash handoff, pending UPI/card/split tracking), receipt & exception recovery | Intention: Execute and track authorized refund payouts across cash and noncash tenders without equating initiation with settlement. Covers handing off cash payouts to Cash Handling (`cash.payments.record_refund_cash_payout`), tracking pending/confirmed UPI, card, or split refunds, handling failed-transfer retries/reversals, and issuing confirmed refund receipts. | `returns.refunds.process_refund` | Returns & Refunds / Refund Management | Returns; Cash Handling; Orders History; Sales Bill History; Administration; Customers | Authorized approved return -> payout intent -> Cash/payment confirmation -> settled refund. | Future |
| Credit-sale refund adjustment | Intention: Route authorized credit-bill returns to the Credit owner for receivable reduction rather than fabricated cash repayment Covers: Posted return/credit-note reference -> Credit allocation/adjustment exactly once. | `returns.refunds.credit_balance_adjustment_handoff` | Returns & Refunds / Refund Management | Returns; Credit & Dues; Sales | Posted return/credit-note reference -> Credit allocation/adjustment exactly once. | Future |
| Store credit issuance handoff | Intention: Request approved voucher/store-credit value from its owning credit policy/ledger. Covers: do not keep a second balance (Approved entitlement -> Credit-owned redeemable value -> linked issuance evidence). | `returns.refunds.store_credit_handoff` | Returns & Refunds / Refund Management | Returns; Customers; Credit & Dues | Approved entitlement -> Credit-owned redeemable value -> linked issuance evidence. | Future |

### 4. Product Exchange

**Purpose:** Handle return-and-replacement workflows as linked operations, with clear price differences and separate accountable stock and payment effects.

**Displayed items:** Original invoice item, exchange eligibility, replacement product, quantities, price difference, balance due/refund, status and linked replacement receipt.

**Submodule visibility key:** `returns.exchanges`. **Current Return-specific screen/service:** None (folder placeholder). **Status:** Proposed; some functions have Future integration dependencies.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Product exchange intake, returned/replacement item selection, net price delta & receipt | Intention: Coordinate linked return-and-replacement exchanges with transparent price difference calculation and inspection-gated stock restock. Covers validating exchange eligibility, selecting returned and available replacement items, computing net price/tax difference (including equal-value exchanges), gating restock on physical inspection, and printing exchange receipts. | `returns.exchanges.calculate_exchange_difference` | Returns & Refunds / Product Exchange | Returns; Sales; Customers; Administration; Inventory; Reports; Cash Handling; Damaged & Rejected Items; SyncEngine | Original approved return value + authorized replacement price/tax -> net delta. | Proposed |
| Post linked replacement sale, multi-item exchange & positive/negative delta settlement handoff | Intention: Finalize single- or multi-line exchanges by posting the linked replacement sale and routing any balance difference to Sales/Cash or Refund Management. Covers collecting positive upgrade differences via Sales/Cash, routing negative differences to `returns.refunds.process_refund`, and posting replacement inventory movements once. | `returns.exchanges.post_replacement` | Returns & Refunds / Product Exchange | Returns; Sales; Cash Handling; Refund Management; Inventory | Approved exchange -> Sales posting and linked replacement reference -> Inventory movements. | Future |

### 5. Damaged & Rejected Items

**Purpose:** Decide physical treatment of returned goods without duplicating Inventory stock ledgers, Supplier claim records or Purchase documents.

**Displayed items:** Inspection queue, condition, inspection notes, sellable/quarantine/scrap decision, approval, stock outcome and supplier-claim link.

**Submodule visibility key:** `returns.damaged_items`. **Current Return-specific screen/service:** None (folder placeholder). **Status:** Proposed; some functions have Future integration dependencies.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Physical return inspection, condition classification, sellable restock approval & Inventory handoff | Intention: Inspect physically returned goods and restock only verified sellable items into Inventory once. Covers queuing returned items, confirming physical receipt, classifying condition (sellable, defective, damaged, expired) with photo/batch evidence, approving sellable restock, invoking `inventory.stock_ledger.record_sale_return`, and logging disposition audit. | `returns.damaged_items.approve_sellable_restock` | Returns & Refunds / Damaged & Rejected Items | Returns; Inventory; Suppliers; Sales; Reports; Inventory Stock Ledger; Administration | Verified condition + authorized decision -> Inventory inward movement request. | Proposed |
| Non-sellable quarantine, batch/expiry validation & supervisor scrap/disposal authorization | Intention: Isolate damaged or expired returned goods from sellable stock and govern write-off disposal. Covers validating batch/expiry details, quarantining non-sellable returns, and authorizing supervised scrap/disposal movements. | `returns.damaged_items.quarantine_return` | Returns & Refunds / Damaged & Rejected Items | Returns; Inventory; Administration | Rejected condition -> Inventory-owned restricted-stock/disposition request. | Future |
| Vendor defect escalation & purchase-return authorization | Intention: Escalate defective or rejected items linked to Purchase receipts/invoices for vendor return-to-supplier handling. Covers linking damaged/rejected goods to original Purchase sources and recording formal purchase-return authorization. | `returns.damaged_items.supplier_return_handoff` | Returns & Refunds / Damaged & Rejected Items | Returns; Suppliers; Purchase | Rejected item + purchase source -> supplier claim / purchase-return review; no automatic credit. | Future |
| Supplier return dispatch handoff | Intention: Trigger Inventory outward movement only after a Purchase/Supplier return is physically dispatched Covers: Confirmed supplier dispatch -> inventory.stock_ledger.record_purchase_return once. | `returns.damaged_items.supplier_dispatch_stock_handoff` | Returns & Refunds / Damaged & Rejected Items | Returns; Purchase; Inventory | Confirmed supplier dispatch -> inventory.stock_ledger.record_purchase_return once. | Future |
| Supplier purchase-return credit-note adjustment | Intention: Register and validate an approved supplier return credit-note reference against its original Purchase invoice and authorized return, then hand off the accepted adjustment to Credit exactly once. Covers: do not fabricate supplier approval, payment or payable settlement (Approved return authorization + verified supplier credit-note evidence + source invoice/branch identity -> idempotent Returns adjustment event -> Credit-owned payable allocation; Inventory movement stays Inventory-owned). | `returns.damaged_items.supplier_credit_adjustment` | Returns & Refunds / Damaged & Rejected Items | Purchase / Purchase History; Suppliers / Supplier Credit & Ledger; Credit & Dues / Supplier Dues | Approved return authorization + verified supplier credit-note evidence + source invoice/branch identity -> idempotent Returns adjustment event -> Credit-owned payable allocation; Inventory movement stays Inventory-owned. | Future |

### 6. Approvals & Disputes

**Purpose:** Govern exception approvals, role-restricted return/refund decisions, risky scenarios and customer disputes without duplicating Administration's role or plan settings.

**Displayed items:** Approval inbox, requested amount, evidence, eligible approvers, decision, override reason, duplicate-risk warning, dispute timeline and audit.

**Submodule visibility key:** `returns.approvals_disputes`. **Current Return-specific screen/service:** None (folder placeholder). **Status:** Proposed; some functions have Future integration dependencies.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Return approval inbox, authority & segregation-of-duties evaluation, approve/reject & direct-call guard | Intention: Govern role-based return approvals and enforce separation of duties and direct-invocation security. Covers routing exception cases to the approval inbox, checking local role/plan limits, prohibiting self-approval, approving or rejecting return requests with reason, and blocking unauthorized direct service calls. | `returns.approvals_disputes.evaluate_approval_authority` | Returns & Refunds / Approvals & Disputes | Returns; Administration; Employees; Sales; Customers; Sales Returns; Inventory; Reports; All consumer modules | Effective local access policy + case amount/reason -> permitted decision. | Proposed |
| High-risk refund override, suspicious-return flags, step-up auth, customer dispute resolution & audit trail | Intention: Control high-risk refund exceptions, customer disputes, and immutable decision auditing. Covers flagging suspicious/repeat return patterns, requiring OS/PIN step-up auth for no-receipt or over-limit overrides, managing customer return disputes from intake to resolution, and logging full actor/decision chronology. | `returns.approvals_disputes.decision_audit_trail` | Returns & Refunds / Approvals & Disputes | Returns; Refund Management; Administration; Customers; SyncEngine; Cash Handling; Customers Communication; Employees; Reports | Branch-local actor identity + state transitions -> immutable audit. | Proposed |

### 7. Return History & Reports

**Purpose:** Provide source-linked searchable operational records and audit evidence; delegate advanced aggregation and exports to Reports & Analytics.

**Displayed items:** Return register, status timeline, refund receipts, original/replacement bill links, staff attribution, reason/category filters, local sync indicator and report handoffs.

**Submodule visibility key:** `returns.history`. **Current Return-specific screen/service:** None (folder placeholder). **Status:** Proposed; some functions have Future integration dependencies.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Return History register, customer-filtered view, case detail, invoice links & refund timeline | Intention: Provide searchable operational traceability for all active-branch returns, refunds, and exchanges. Covers filtering cases by date, customer, bill, reason, or condition, viewing item-level case details and refund settlement timelines, and linking to original/replacement Sales invoices. | `returns.history.customer_return_history` | Returns & Refunds / Return History & Reports | Returns; Sales; Orders; Customers; Reports; Inventory; Customers Directory; Cash Handling | Selected customer and active branch -> Returns-owned filtered history. | Proposed |
| Staff involvement attribution, return receipt reprint, tamper-evident trail & Reports/export handoff | Intention: Preserve immutable return correction trails, support receipt reprints, and supply audited facts to Reports and Administration. Covers tracking initiator/inspector/approver staff attribution, reprinting return/credit-note/refund slips, showing local sync status, and handing off analytics/exports to Reports and Admin. | `returns.history.analytics_handoff` | Returns & Refunds / Return History & Reports | Returns; Employees; Reports; Sales; Customers; Administration; Dashboard; Administration Backup & Sync | Finalized return/refund/exchange states -> read-only local aggregated consumers. | Future |

## C. Cross-Module Dependency Matrix

**Cross-module dependency rows: 26.** An entry owned by another module is a dependency, not a duplicate Returns feature. Provisional external owner keys are quoted only as existing references that require future verification; they must not be silently seeded as live feature codes.

| Function Key | Owner | Consumers | Expected Interaction |
| --- | --- | --- | --- |
| `returns.sales_returns.lookup_original_invoice` | Returns / Sales Returns | Sales Bill History; Orders History | Use immutable posted Sales source/lines; verify branch and eligibility. |
| `returns.sales_returns.post_sale_return` | Returns / Sales Returns | Sales; Inventory; Credit & Dues; Reports; Customers | Authorize a single sale correction; delegate stock and due effects to their owners. Linked approved credit-note evidence; original bill remains unchanged. |
| `sales.history.open_returns_for_invoice` | Sales / Bill History | Returns / Sales Returns | Sales owns source-invoice handoff only; Returns owns validation/posting. |
| `orders.history.returns_handoff` | Orders / Order History | Returns / Sales Returns | Orders links posted invoice after order lifecycle; cancellation before posting stays Orders-owned. |
| `returns.sales_returns.calculate_return_value` | Returns / Sales Returns | Sales; Reports; Cash Handling | Apply original price, discounts and tax allocations to approved return value. |
| `returns.refunds.calculate_refundable_balance` | Returns / Refund Management | Sales; Cash Handling; Credit & Dues | Limit payout to approved unrefunded entitlement; read owner settlement records. |
| `returns.refunds.process_refund` | Returns / Refund Management | Sales; Orders; Cash Handling; Customers | Canonical refund operation referenced in Orders expectations; confirmation requires payout owner evidence. Cash records actual drawer outflow and reconciles shift, not Returns. |
| `returns.refunds.credit_balance_adjustment_handoff` | Returns / Refund Management | Credit & Dues; Sales; Customers | Credit owns reduction/allocation of outstanding receivables after approved reversal. |
| `returns.refunds.store_credit_handoff` | Returns / Refund Management | Credit & Dues; Customers | Credit/value-ledger owner issues and redeems store credit; Returns only authorizes source entitlement. |
| `cash.payments.make_supplier_payment` | Cash / Payments (provisional) | Purchase; Suppliers; Returns | Supplier payout owner key is provisional; Returns may only link evidence when applicable. |
| `returns.exchanges.post_replacement` | Returns / Product Exchange | Sales; Inventory; Cash Handling; Refund Management | Link original reversal to one replacement posting and owner-controlled stock/money. Reuse returns.refunds.process_refund; never implement a second settlement path. |
| `inventory.stock_ledger.record_sale_return` | Inventory / Stock Ledger | Returns; Sales; Reports | Only inspected eligible sellable goods generate an inward stock movement. |
| `inventory.stock_ledger.record_purchase_return` | Inventory / Stock Ledger | Returns; Purchase; Suppliers | Only approved physically dispatched purchase returns generate outward stock movement. |
| `returns.damaged_items.supplier_return_handoff` | Returns / Damaged & Rejected Items | Purchase; Suppliers; Inventory | Inspect/approve a defect escalation; Supplier/Purchase coordinate claim and source documents. |
| `returns.damaged_items.supplier_dispatch_stock_handoff` | Returns / Damaged & Rejected Items | Purchase; Inventory | Documented dispatch triggers the single Inventory purchase-return movement. |
| `returns.approvals_disputes.evaluate_approval_authority` | Returns / Approvals & Disputes | Administration; Employees | Read local cached actor/role/plan policy; do not duplicate Admin policy editing. |
| `returns.approvals_disputes.decision_audit_trail` | Returns / Approvals & Disputes | Administration; Employees; Reports | Read-only cross-domain evidence of initiator, approver and correction history. |
| `returns.history.customer_return_history` | Returns / Return History & Reports | Customers / Customer Directory | Preserve the exact referenced owner key; Customers opens authorized Returns history. |
| `returns.history.analytics_handoff` | Returns / Return History & Reports | Dashboard; Reports & Analytics; Administration; Reports | Return and confirmed refund facts feed aggregates; no duplicate KPI/analytics engines. Supply guarded return facts to existing generic export/report owner; no parallel exporter. |
| `customers.loyalty_rewards.reverse_points_for_return_or_void` | Customers / Loyalty & Rewards | Returns; Sales | Customer loyalty owner applies one adjustment after confirmed Returns event. |
| `employees.incentives_performance.return_commission_adjustment` | Employees / Incentives & Performance | Returns; Sales; Payroll | Employee owner adjusts attributed sales incentives after finalized return. |
| `credit.accounts.customer_outstanding` | Credit & Dues / Customer Credits & Supplier Dues (provisional) | Returns; Customers; Sales; Dashboard | Credit owns receivable balance and ageing; Returns references verified adjustments only. |
| `credit.supplier_dues.supplier_outstanding` | Credit & Dues / Customer Credits & Supplier Dues (provisional) | Returns; Suppliers; Purchase | Credit owns supplier payable position after authorized supplier credit note. |
| `admin.business_settings.invoice_numbering` | Administration / Business Settings | Returns; Sales | Settings define applicable number policy; document issuance stays with business owner. |
| `branches.stock_transfer.receipt_discrepancy` | Branches / Stock Transfer | Returns; Inventory | Transfer discrepancies belong to Branches/Inventory, not customer return postings. |
| `returns.damaged_items.supplier_credit_adjustment` | Returns / Damaged & Rejected Items | Credit & Dues, Purchase History, Suppliers | Authorize verified supplier purchase-return credit-note adjustment so Credit offsets supplier payable once. |

### Ownership and lifecycle boundary decisions

- **Sales & Billing:** owns original bill, posted invoice facts, original payment facts and replacement sale posting. Returns owns eligibility, return authorization, credit-note correction and refund entitlement; a posted sale cannot be silently deleted.
- **Orders & Tables:** owns live order cancellation, table and kitchen handling. A billed/posted order may only hand off to Returns. Pre-bill order cancellation is not a refund.
- **Inventory & Stock:** owns stock ledger, balances, validation and adjustments. Returns supplies authorized inward or outward reasons exactly once and may not independently change quantity.
- **Cash Handling:** owns drawer payment movement, cash disbursement proof and reconciliation. UPI/card verification is not inferred from an entered reference; refund authorization is not proof of settlement.
- **Credit & Dues:** owns debtor and supplier payable balances, repayment allocation, due ageing and credit/store-value policy. Customer credit purchase reversal must not produce an unearned cash refund.
- **Customers:** owns customer master, communications consent and loyalty. Customer-linked return history is a Returns view; loyalty point reversal is Customers-owned.
- **Purchase and Suppliers:** own purchase bills, supplier relationship, claim coordination and vendor payable source. Returns may supply defective-item authorization and inspection; supplier credit-note owner key remains unresolved.
- **Administration and Employees:** Admin owns role/plan/business configuration; Employees owns staff attribution/commission corrections. Returns records its own approval case and source-linked audit without editing identity or salary masters.
- **Dashboard and Reports & Analytics:** consume return/confirmed-refund facts and develop their own summaries, trends and export presentation. Returns history is an operational register, not a second advanced analytics subsystem.
- **Branches:** owns narrowly authorized inter-branch stock transfer; the device's POS remains a single-branch view. Transfer discrepancy is not a general customer/supplier return.
- **SyncEngine and SystemSync:** reuse existing business-event synchronization versus centrally managed module/feature-policy distribution. Neither may become a cloud-dependent Returns calculation engine.

## D. Functional, Security and Offline Acceptance Criteria

1. Module `returns` hidden (`0`) removes all module entries; submodule/function disabled (`0`) removes every linked control and consumer entry point. Tests must also call the owner operation directly and confirm authorization failure without mutation.
2. The activated, authorized branch identity is applied to every invoice search, return case, refund, replacement, stock effect, report query and synchronized operation; cross-branch IDs are rejected without data leakage.
3. Return lookup accepts only an eligible originally posted Sales record and links actual original item references. Draft/unposted orders are handled by their owning module.
4. Full and partial returns use per-line remaining eligible quantities and approved unit precision; repeated returns may not exceed the amount originally sold.
5. Original invoice totals stay historically intact; approved corrections are source-linked, traceable and posted once.
6. Return requests, inspections and approvals do not themselves issue money, record stock inward, create payable/receivable balances or mark an UPI/card transaction confirmed.
7. Return valuation uses saved original price, discount, tax allocation and rounding rather than today's selling price; any legal tax/credit-note constraints must be validated before implementation.
8. Only physically received and inspected sellable goods qualify for Inventory restocking; rejected, damaged and quarantined goods remain unavailable until owner-approved treatment.
9. A vendor return does not reduce stock before documented dispatch; the Inventory-owned outward posting is never duplicated by Purchase or Returns.
10. Cash refund confirmation requires an authorized Cash movement; UPI/card refund remains pending until a supported verified outcome is recorded.
11. Confirmed refund value never exceeds the approved remaining entitlement, including multiple refunds, exchanges, device retries and settlement adjustments.
12. A no-receipt or out-of-window exception requires a recorded authorized approver and explicit reason; an exception must not fabricate an original invoice.
13. Refunds of outstanding credit transactions change Credit-owned receivables through one verified adjustment and do not fabricate cash returned to the customer.
14. A replacement exchange links return, new-sale and differential collection/refund facts while each owner performs its own validation and posting.
15. A repeated source operation, offline retry or server replay yields one logical outcome; unresolved independent offline-device conflicts are explicitly flagged for reconciliation rather than incorrectly marked complete.
16. All initiation, inspection, approval, payout and correction actions record actor, branch, source, status and chronology; settled records cannot be silently edited or deleted.
17. Customers, Employees, Suppliers, Sales, Orders, Dashboard and Reports can open only the same canonical owner function after independent feature/access validation.
18. With no network, locally permitted drafts, approvals and history remain usable in the active branch. Sync status is an indicator, not a prerequisite for local business calculations.
19. Android/mobile and Windows/desktop surfaces follow the existing UI Kit/theme patterns; no unapproved new structural layers, folders or alternative database managers are needed for this specification.
20. No implementation claim is made until source code and focused tests verify both the underlying operation and its canonical visibility/permission enforcement.

## E. Open Decisions / Conflicts / Needs Verification

| Ref | Decision / Conflict | Current Position and Required Follow-up |
| --- | --- | --- |
| NV-01 | Returns feature-key catalog | `returns` is the actual module ID and directory. None of the seven proposed `returns.<submodule>` or function keys has been verified in live local/synced feature catalog; approve and reconcile before implementation. |
| NV-02 | Return screens and services | `lib/features/returns/` contains only `.gitkeep`. There is no operational Returns-specific Dart page, service or test on the inspected tree. All Returns functions are Proposed/Future. |
| NV-03 | Credit & Dues module catalog | The 15-folder approved structure has no `credit/` directory. Credit ownership is agreed conceptually, but exact `credit.*` keys, availability and module placement are unresolved; do not create a folder. |
| NV-04 | Existing provisional purchase return key | Purchase documentation mentions `returns.damaged_items.supplier_credit_adjustment`, implying an eighth `purchase_returns` submodule, while the discussed Returns UI scope has seven. Treat that key as **provisional reference only**. Decide whether to extend or remap under an approved seven-submodule owner before catalog publication; do not register both. |
| NV-05 | Cash Handling ownership and refund gateway | The `cash/` folder is currently a placeholder; actual drawer payout, external payment verification, refund proof and canonical `cash.*` operation keys require design and implementation. |
| NV-06 | Supplier refund and credit note | Purchase, Suppliers, Credit and Returns references describe related vendor claims. The final owner for supplier credit-note issuance, payable offset and cash reimbursement needs explicit agreement; no supplier cash settlement should be assumed. |
| NV-07 | Return policy and authorization | Return windows, consumable/non-returnable rules, amount ceilings, who can override, independent approver policy, receipt-free exceptions and dispute escalation are not finalized. |
| NV-08 | Tax, discounts and invoice corrections | Original-invoice adjustment allocation, inclusive/exclusive tax, GST-compliant credit note, product unit precision and rounding rules require formal sign-off before postings. |
| NV-09 | Exchange settlement contract | Owner and atomicity of replacement Sales posting, differential payment and negative-value refund need implementation-level integration and tests. |
| NV-10 | Offline cross-device conflicts | Current SyncEngine exists, but exactly-once cross-device return and refund processing while multiple devices are independently offline cannot be proven by local-only validation. Final conflict/settlement authority contract is pending. |
| NV-11 | Stock disposition lifecycle | Inspection, quarantine, warranty, damaged disposal, serial/batch evidence and exact Inventory ledger handoff contracts are unimplemented. |
| NV-12 | Security and sensitive evidence | Final permissions for photos, identity evidence, no-receipt processing, offline sensitive refunds and protected exports need privacy/security approval. |
| NV-13 | Report ownership versus Returns history | Detailed return register remains Returns-owned; advanced trends and bulk exports are Reports/Admin-owned. Exact report feature gates and consumer navigation require synchronization. |
| NV-14 | Shared receipt and printer contract | Which existing print/share widgets support return acknowledgments, statutory credit notes and confirmed refund receipts must be verified before implementation. |
| NV-15 | Direct conversation and incomplete module references | The current Returns outline, prior KALLAH architecture discussions and seven published sibling functional documents were consulted; complete verbatim links to every one of the 15 conversations and any uncommitted draft were not independently available. Treat missing exact transcripts as Needs Verification. |
| NV-16 | Global navigation and run-time gate | Shared app shell/module cache exist, but no Returns page or per-function Returns runtime guard is implemented. The `status: enable` bundled seed is not final activated-device policy. |

## F. Source References and Verification Scope

### Current repository sources (read only; `v1.0.1`)

- [Repository branch](https://github.com/mani-baskar/App_Kallah_POS/tree/v1.0.1) — target and direct module structure.
- [`lib/features/returns/`](https://github.com/mani-baskar/App_Kallah_POS/tree/v1.0.1/lib/features/returns) — existing `.gitkeep` placeholder; no Returns Dart implementation.
- [`Returns & Refunds.json`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/Data%20Inject/Modules/Returns%20%26%20Refunds.json) — verified module ID `returns`, group, seed visibility.
- [`.ai/AGENT_RULES.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/AGENT_RULES.md) — approved direct folder structure, reuse/approval/scope rules.
- [`.ai/PROJECT_CONTEXT.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/PROJECT_CONTEXT.md) — historical and progressively updated implementation decisions; earlier portions may describe an outdated skeleton, so current branch inspection takes precedence.
- [`lib/app.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/app.dart) and [`lib/core/common/app_data_provider.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/app_data_provider.dart) — app shell, module listing and activated local module/feature reads.
- [`lib/core/database/app_database.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/app_database.dart) — local database and existing system-feature read contract; inspected for integration context only, not specified here.
- [`lib/features/sales/sales_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_service.dart) and [`lib/features/inventory/inventory_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/inventory_service.dart) — existing invoice posting/immutability and branch inventory operations.
- [`lib/features/orders/orders_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/orders_service.dart) — Orders lifecycle reference.
- [`lib/core/common/sync_engine.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/sync_engine.dart) and [`lib/core/system_sync/system_sync.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/system_sync/system_sync.dart) — separate business sync and configuration distribution facilities.

### Existing related Functional Expectation documents inspected

- [`lib/features/administration/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/Functional%20Expectation.md) — canonical ownership and existing/future integration references.
- [`lib/features/branches/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/branches/Functional%20Expectation.md) — canonical ownership and existing/future integration references.
- [`lib/features/customers/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/customers/Functional%20Expectation.md) — canonical ownership and existing/future integration references.
- [`lib/features/employees/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/employees/Functional%20Expectation.md) — canonical ownership and existing/future integration references.
- [`lib/features/inventory/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/Functional%20Expectation.md) — canonical ownership and existing/future integration references.
- [`lib/features/orders/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/Functional%20Expectation.md) — canonical ownership and existing/future integration references.
- [`lib/features/purchase/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/purchase/Functional%20Expectation.md) — canonical ownership and existing/future integration references.
- [`lib/features/sales/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/Functional%20Expectation.md) — canonical ownership and existing/future integration references.
- [`lib/features/suppliers/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/suppliers/Functional%20Expectation.md) — canonical ownership and existing/future integration references.

### Project discussion topics consulted

- **21 November 2026 — Returns & Refunds Module Development (this conversation):** seven-submodule scope and explicit no-duplication boundaries; current documentation request and file-only approval.
- **21 November 2026 — Sales Billing, Inventory, Orders & Tables, Purchase, Suppliers, Customers, Employees, Dashboard, Reports & Analytics, Credit & Dues and Administration discussions:** owner boundaries, offline-first guarantees, visibility design and provisional external feature-key references. Direct, complete transcript URLs were not independently verified and are not fabricated.
- **October–November 2026 — KALLAH shared architecture and module separation:** reuse-first inventory/payment engines, immutable sale corrections, source-linked return/posting, offline/local transactions, idempotent synchronization, separation of requested versus completed financial and physical effects.

## G. Documentation-Only Change Boundary and Coverage

- **Total submodules:** 7 (all Proposed; none operationally implemented under Returns).
- **Total unique Returns-owned function rows:** 23.
- **Status breakdown:** 13 Proposed; 10 Future; 0 Implemented.
- **Cross-module dependency matrix rows:** 26.
- **Open decisions / Needs Verification entries:** 16.
- **Permitted write scope:** only this `Functional Expectation.md` at the already existing `lib/features/returns/` directory on `v1.0.1`. No Dart code, UI, test, folder, database, feature configuration, API or other file is changed by this documentation task.
