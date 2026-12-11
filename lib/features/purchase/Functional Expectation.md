# KALLAH POS — Purchase Module Functional Expectation

**Document type:** Functional requirements, canonical ownership, and cross-module integration contract; not permission to implement screens, services, databases, feature configuration, APIs, or other files.  
**Repository:** mani-baskar/App_Kallah_POS  
**Branch:** v1.0.1  
**File:** lib/features/purchase/Functional Expectation.md  
**Research date:** November 21, 2026  
**Runtime target:** Flutter/Dart for Android mobile and Windows desktop, strictly offline-first.

## A. Module Overview

**Module name:** Purchase.  
**Verified module identity:** purchase (bundled module metadata and activated app_modules navigation).  
**Module visibility key:** purchase. Activated local SQLite app_modules is the authoritative module display source; 0 = Hide, 1 = Show.  
**Purpose:** Manage procurement requests and approvals, purchase orders and direct purchases, receipt verification, supplier invoice validation/costing, and local purchase-document history for the device's one authorized active branch.  
**Primary responsibility:** Purchase owns procurement intent, document workflow, receiving approval, and purchase invoice posting. Supplier identity/quotations, stock movements, supplier payment allocation, returns, operating expenses, and analytical reports remain with their respective owner modules.  
**Total submodules:** **6 proposed; 0 Purchase-specific submodule screens currently implemented.**

| Order | Submodule | Visibility key | Boundary |
| --- | --- | --- | --- |
| 1 | Overview | purchase.overview | Local purchase workflow summary and navigation, not detailed analytics |
| 2 | Purchase Planning | purchase.planning | Requests, category/type and purchasing authorization; reuse supplier quotations |
| 3 | Purchase Orders | purchase.orders | PO lifecycle, direct purchase intake and order status |
| 4 | Goods Receiving | purchase.receipts | GRN verification and acceptance; delegate actual stock posting to Inventory |
| 5 | Purchase Invoices | purchase.invoices | Supplier bill matching, GST/discount/freight, cost allocation and payable event |
| 6 | Purchase History | purchase.history | Purchase document traceability, status, audit and reprint; not Reports analytics |

### Verified implementation and status distinctions

| Classification | Evidence and limitation |
| --- | --- |
| Implemented — shared foundation | The existing purchase folder contains only .gitkeep; Purchase.json defines the purchase module ID, title, icon, order and initial enabled seed. lib/app.dart loads activated modules from local SQLite and falls back to generic module presentation if a dedicated screen is absent. This does not constitute a working Purchase workflow. |
| Implemented — shared foundation | AppDatabase reads activated app_modules and active-branch app_features, and SystemSync updates scoped module/feature catalog and branch roster. These are storage/distribution capabilities, **not** verified Purchase function-level authorization or approved canonical key registrations. |
| Implemented — shared foundation | InventoryService provides branch-scoped product, stock and low-stock reads and Inventory's existing physical-count adjustment; Administration's local import workflow validates and commits supported master data. No Purchase GRN, PO or invoice posting is implemented by these functions. |
| Implemented — shared UI component | UiSubModuleNavigation offers Overview-first presentation, enabled-item filtering, selection/swipe synchronization, reordering support, and idle navigation auto-hide. Purchase has not yet wired its six tabs or tab-order persistence. |
| Proposed | All routine Purchase-owned UI and workflows specified in the functional tables below. A Proposed entry is a requirement, not executable functionality. |
| Future | Advanced or externally dependent services, including supplier-confirmed integration, Credit & Dues settlement, purchase-return credit adjustment, and completed Inventory receipt posting until explicitly implemented and verified. |
| Needs Verification | Actual centrally provisioned Purchase submodule/function key catalog, plan/role entitlement rules, exact per-key feature enforcement, Purchase record lifecycle, verified cross-module owner services, and comprehensive transcripts/links for every other module conversation. |

### Mandatory shared behavior and architecture boundaries

1. **Single authorized branch:** Resolve tenant and active branch from the activated device/session and locally verified SQLite context. Every list, lookup, approval, amount, audit entry, receipt and invoice must be scoped to that branch_id. Never accept a different branch_id from route parameters, documents, QR codes, incoming supplier messages, or UI selections. No cross-branch comparison, all-branches filter, other-branch balances, or branch switching.
2. **Offline-first processing:** Business reads, decisions, validations, and durable writes are local SQLite operations. Network loss cannot turn a valid local workflow into an online-only workflow. Hosting is only backup, authorized business sync/relay, and centrally owned configuration distribution. Server responses do not bypass local branch/role validation.
3. **Module, submodule, function gates:** Local app_modules purchase = 0 hides the complete Purchase surface. Locally effective app_features submodule keys such as purchase.receipts and function keys such as purchase.receipts.approve_or_reject_receipt must be independently enforced: 0 hides/disables the tab, button, menu, chart, shortcut, action and every entry point. A value of 1 still requires active tenant/branch, authenticated actor, role, plan and action authorization; direct invocation must fail closed and show an appropriate access/plan-upgrade message.
4. **Single canonical function ownership:** Use lowercase snake_case in dot-separated owner_module.owner_submodule.function keys. A reused owner function keeps the owner's key in Purchase; do not introduce purchase aliases for Supplier quotation comparison, Inventory stock postings, Cash payments, Credit settlements, Returns credit notes, Admin access controls or Reports analytics. Proposed key names are documentation contracts pending catalog reconciliation.
5. **No stock/payable on PO:** Creating, approving, sending or acknowledging a PO changes neither inventory quantity nor supplier payable. A supplier dispatch notice is not a stock receipt.
6. **Receipt ownership:** Purchase authorizes the accepted quantities after physical validation. Only the Inventory-owned stock-ledger operation may create the corresponding inbound stock effect, exactly once per accepted source event. Draft, rejected, duplicated or unaccepted receipts produce no stock effect.
7. **Invoice ownership:** Purchase posting validates the supplier invoice against applicable PO/GRN and posts one payable-origin event for Credit & Dues; it must not increase stock again. Reposting, retrying or syncing the same invoice must never double-book payable or landed cost. Direct purchases use the same receipt and invoice guards without fabricating a PO.
8. **Payments and returns:** Cash Handling performs confirmed supplier disbursement, Credit & Dues manages supplier balances and payment allocations, and Returns & Refunds owns supplier return/credit adjustment lifecycle. A return only causes Inventory stock-out after authorized physical dispatch; never change these ledgers from an editable Purchase field.
9. **Purchase classifications:** Record resale products, raw materials/ingredients, packaging and consumables as purchase classifications, linked to Inventory-owned item identity, unit precision and product type. Ownership of manufacturing yield/recipe consumption is outside Purchase and requires a separate approved future contract.
10. **Consistency and auditability:** Draft versus approved versus posted status must be evident. Preserve original quantities, tax bases, discounts, purchase rates, source references, actor/time and amendments. Never silently replace historic prices or delete posted transaction evidence. Use a single transaction boundary for logically atomic local postings, and source-specific idempotency on retry/sync.
11. **Shared UX:** Overview remains first and must not be moved. Reuse existing common navigation, visual themes and widgets; other tab ordering and auto-hide behavior may use UiSubModuleNavigation after authorized integration. A disabled tab must not be reachable via swipe, deep link or stale shortcut.
12. **Documentation-only:** This document defines expected behavior without proposing any CREATE/ALTER SQL, local/hosting schema, migrations, remote API endpoints, or creation of new Dart/source/configuration files.

**Status legend:** **Implemented** = the exact underlying shared functionality has been verified in the existing branch (not necessarily integrated into Purchase); **Proposed** = Purchase UI/operation or integration design only; **Future** = dependent on a separately approved or presently unverified owner workflow. A row's status never implies that its canonical feature gate has been deployed.

## B. Submodule Functional Tables

### 1. Overview

**Purpose:** Show only the current branch's actionable procurement state and navigation without replicating Dashboard KPI assembly or Reports & Analytics.  
**Display items:** Pending requests, open POs, due receipts, invoice exceptions, recent purchase records, current-branch label, supplier due readout and permission-filtered shortcuts.  
**Submodule visibility key:** purchase.overview. All submodule functions and entry points disappear when locally disabled; each child owner key is checked separately.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Purchase overview workspace, pending requests, recent activity & quick actions | Intention: Present the active-branch procurement summary and role-filtered navigation. Covers opening Overview, counting pending purchase requests, listing recent branch procurement events, and rendering quick shortcuts to permitted Purchase tabs. | purchase.overview.open | Purchase / Overview | Purchase; app shell; Planning; Overview; Purchase History; Dashboard; all Purchase tabs | Activated module + actor policy → local branch-scoped landing | Proposed |
| Branch purchase status | Intention: Present branch-specific active purchase counts/status for permitted Branches navigation, never organization totals Covers: Purchase document states → local scoped status card. | purchase.overview.branch_purchase_status | Purchase / Overview | Purchase; Branches / Branch Performance | Purchase document states → local scoped status card | Proposed |
| Open PO indicator | Intention: Count approved/open/partial orders and link to the same Purchase order records Covers: Purchase order state → filtered count and owner detail link. | purchase.overview.open_order_count | Purchase / Overview | Overview; Orders; Suppliers | Purchase order state → filtered count and owner detail link | Proposed |
| Expected receipts | Intention: Show overdue/upcoming receipt commitments without treating them as delivered Covers: PO references + Supplier-owned delivery commitments → pending receipt list. | purchase.overview.expected_receipts | Purchase / Overview | Goods Receiving; Suppliers | PO references + Supplier-owned delivery commitments → pending receipt list | Proposed |
| Invoice exceptions | Intention: Flag duplicate, unmatched or disputed invoices for owner review without changing posted totals Covers: Invoice match/validation state → exception card. | purchase.overview.invoice_exception_count | Purchase / Overview | Invoices; Administration | Invoice match/validation state → exception card | Proposed |
| Low-stock context | Intention: Reuse Inventory's current-branch low-stock summary. Covers: no Purchase-owned duplicate replenishment calculation (Inventory stock/reorder calculations → read-only warning/link). | inventory.reorder_alerts.low_stock_summary | Inventory & Stock / Reorder & Alerts | Purchase Overview; Planning; Dashboard | Inventory stock/reorder calculations → read-only warning/link | Implemented |
| Supplier outstanding context | Intention: Show Credit-owned current-branch supplier due balance only when its access policy allows Covers: Credit payable/settlement ledger → read-only aggregate. | credit.supplier_dues.supplier_outstanding | Credit & Dues / Customer Credits & Supplier Dues (provisional) | Purchase Overview; Suppliers; Credit & Dues | Credit payable/settlement ledger → read-only aggregate | Future |

### 2. Purchase Planning

**Purpose:** Plan procurement demand and control approval without duplicating Supplier-owned quotation lifecycle or Inventory-owned reorder calculations.  
**Display items:** Request drafts, requested items/quantities, needed dates, classification, supplier offer links, quote comparison preview, request approvals and PO conversion.  
**Submodule visibility key:** purchase.planning.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Purchase planning workspace, request creation/filtering, classification & demand schedule | Intention: Capture and organize branch procurement demand before order issuance. Covers browsing/filtering requests, drafting purchase requests with justification, classifying intent (resale, raw material, packaging, consumable), and specifying unit-precise quantities and need-by dates. | purchase.planning.create_purchase_request | Purchase / Purchase Planning | Purchase; Overview; Employee; Orders; Invoices; Inventory; Goods Receiving; Suppliers | Authorized actor + local item selection → local request draft | Proposed |
| Inventory product selector | Intention: Reuse the Inventory product code/unit/category lookup. Covers: no duplicate product or unit registry (Authorized product master → request or order line selection). | inventory.products.product_lookup | Inventory & Stock / Products | Purchase Planning; Orders; Receiving | Authorized product master → request or order line selection | Proposed |
| Supplier RFQ handoff | Intention: Open Suppliers' RFQ function from a validated request. Covers: do not create a Purchase quotation engine (Purchase demand → Supplier-owned local RFQ draft). | suppliers.quotations_comparison.prepare_rfq | Suppliers / Quotations & Comparison | Purchase Planning; Suppliers | Purchase demand → Supplier-owned local RFQ draft | Proposed |
| Comparable supplier offers | Intention: Show Supplier-owned normalized price and pack-size comparison, with access checks Covers: Supplier quote lines + Inventory units → read-only comparison. | suppliers.quotations_comparison.price_comparison | Suppliers / Quotations & Comparison | Purchase Planning; Suppliers | Supplier quote lines + Inventory units → read-only comparison | Proposed |
| Estimated offer cost | Intention: Display Supplier-owned pre-PO quote estimate, explicitly distinct from final invoice landed cost Covers: Offer price/freight assumptions → non-posting estimate. | suppliers.quotations_comparison.estimated_landed_cost | Suppliers / Quotations & Comparison | Purchase Planning; Suppliers | Offer price/freight assumptions → non-posting estimate | Proposed |
| Selected offer handoff | Intention: Accept Supplier-owned sourcing recommendation as a proposed PO source, not an approved order Covers: Supplier selected offer → Purchase order draft reference. | suppliers.quotations_comparison.select_offer | Suppliers / Quotations & Comparison | Purchase Planning; Orders | Supplier selected offer → Purchase order draft reference | Proposed |
| Purchase request approval/rejection & idempotent conversion to PO draft | Intention: Authorize internal procurement demand and convert approved requests into Purchase Order drafts once. Covers enforcing role/plan approval rules with audit reason and converting approved requests (with optional selected Supplier quote) into a PO draft without duplicate conversion. | purchase.planning.approve_or_reject_request | Purchase / Purchase Planning | Employees; Purchase Orders; Administration; Suppliers | Review decision → request state + audit event | Proposed |

### 3. Purchase Orders

**Purpose:** Own order issuance, updates, fulfillment status and PO-free direct purchase intake; never post stock or supplier payable from order actions.  
**Display items:** Draft/open/approved orders, supplier and line details, request/quote links, direct purchase form, partial fulfillment, approvals, confirmation status and order document.  
**Submodule visibility key:** purchase.orders.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Purchase Orders workspace, PO & direct-purchase creation, draft editing & line validation | Intention: Originate and validate Purchase Orders and PO-free direct purchase records without premature stock or payable posting. Covers filtering branch POs, creating/editing draft POs from planning demand or Supplier quotes, registering direct purchases, and validating unit precision and negotiated rates. | purchase.orders.create_purchase_order | Purchase / Purchase Orders | Purchase; Suppliers; Suppliers / Quotations & Comparison; Receiving; Invoices; Purchase Planning | Valid supplier + Inventory items + optional request/quote → PO draft | Proposed |
| PO detail view, role approval & issuance, printable/shareable PO copy & status timeline | Intention: Authorize, issue, print/share, and track Purchase Orders through fulfillment. Covers viewing canonical PO details, enforcing role approval to issue the order, generating printable/shareable PO documents, and displaying the draft-to-closure status timeline. | purchase.orders.purchase_order_detail | Purchase / Purchase Orders | Suppliers / Purchase Coordination; Purchase History; Suppliers; Planning; Overview | Branch-scoped order reference → canonical detail | Proposed |
| Amend or cancel order | Intention: Control open order amendments/cancellation. Covers: protect accepted receipts and posted invoices from retroactive change (Order status + receipt/invoice references → permitted transition). | purchase.orders.amend_or_cancel_order | Purchase / Purchase Orders | Suppliers / Purchase Coordination; History | Order status + receipt/invoice references → permitted transition | Proposed |
| Request supplier confirmation | Intention: Reuse Suppliers' communication action. Covers: an outbound draft does not prove delivery or acceptance (Issued PO + supplier contact → user-confirmed message handoff). | suppliers.purchase_coordination.request_confirmation | Suppliers / Purchase Coordination | Purchase Orders; Suppliers | Issued PO + supplier contact → user-confirmed message handoff | Proposed |
| Supplier acknowledgement | Intention: Read Supplier-owned accepted/rejected terms. Covers: Purchase decides whether a PO amendment is required (Supplier response → local coordination event → order review). | suppliers.purchase_coordination.record_acknowledgement | Suppliers / Purchase Coordination | Purchase Orders; Suppliers | Supplier response → local coordination event → order review | Proposed |
| Delivery promise | Intention: Display Supplier-owned commitment and changed-date history, not a GRN or inventory entry Covers: Supplier promise → expected delivery timeline. | suppliers.purchase_coordination.delivery_commitment | Suppliers / Purchase Coordination | Purchase Orders; Receiving | Supplier promise → expected delivery timeline | Proposed |
| Pending supplier orders (read-only) | Intention: List this branch's unfulfilled supplier purchase orders, filterable by supplier and approved order status, without creating or changing a PO Covers: Existing branch-scoped Purchase order records + supplier identity + authorized status filters → read-only pending order list; reuse Purchase order lifecycle. | purchase.orders.pending_supplier_orders | Purchase / Purchase Orders | Purchase Orders; Suppliers / Overview; Suppliers / Purchase Coordination | Existing branch-scoped Purchase order records + supplier identity + authorized status filters → read-only pending order list; reuse Purchase order lifecycle. | Proposed |

### 4. Goods Receiving

**Purpose:** Validate physical supplier deliveries, record accepted/rejected quantities, and authorize one Inventory-owned inward movement per accepted receipt.  
**Display items:** Pending deliveries, supplier/PO or direct-purchase reference, GRN detail, expected/received/accepted/rejected quantities, shortage/damage notes, partial balance and receipt approval.  
**Submodule visibility key:** purchase.receipts.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Goods Receiving workspace, pending delivery queue, PO/direct GRN draft & item inspection | Intention: Capture and inspect physical supplier deliveries against issued POs or direct purchases. Covers viewing outstanding order deliveries, creating PO-linked or direct-purchase GRN drafts, and comparing ordered, delivered, accepted, and rejected quantities. | purchase.receipts.create_goods_receipt | Purchase / Goods Receiving | Purchase; Inventory; Purchase Overview; Suppliers; Purchase Orders; Invoices | Supplier delivery + purchase reference → local draft receipt | Proposed |
| Partial receipt status | Intention: Show open, partially received and fully received state based only on accepted GRNs Covers: Accepted GRN quantities → remaining-order status. | purchase.receipts.partial_receipt_status | Purchase / Goods Receiving | Suppliers / Purchase Coordination; Purchase Orders | Accepted GRN quantities → remaining-order status | Proposed |
| Shortage/damage/expiry inspection, GRN approval/rejection, duplicate guard & GRN detail | Intention: Authorize verified goods receipts and lock accepted quantities for once-only Inventory inward posting. Covers recording shortage/damage/expiry findings, approving or rejecting the GRN under role/branch guards, blocking duplicate GRN submissions, and viewing full GRN details. | purchase.receipts.approve_or_reject_receipt | Purchase / Goods Receiving | Suppliers; Returns & Refunds; Inventory; Administration; Purchase History | Reviewed draft → accepted/rejected GRN event | Proposed |
| Post accepted stock once | Intention: Delegate exactly one accepted-inward event to Inventory. Covers: GRN draft or rejected items must never move stock (Approved GRN + source identity → Inventory-owned idempotent inward movement). | inventory.stock_ledger.record_purchase_receipt | Inventory & Stock / Stock Ledger | Purchase / Goods Receiving; Suppliers | Approved GRN + source identity → Inventory-owned idempotent inward movement | Future |
| Supplier dispatch cross-check | Intention: Show Suppliers' dispatch reference as evidence only. Covers: it cannot authorize receiving automatically (Supplier dispatch notice → optional GRN reference, no stock effect). | suppliers.purchase_coordination.dispatch_reference | Suppliers / Purchase Coordination | Purchase / Goods Receiving; Suppliers | Supplier dispatch notice → optional GRN reference, no stock effect | Proposed |

### 5. Purchase Invoices

**Purpose:** Validate supplier commercial invoices, match receiving and order evidence, calculate tax/discount/landed cost, and originate exactly one Credit-owned supplier payable without re-posting inventory.  
**Display items:** Supplier invoice list, supplier bill number/date, purchase/GRN references, item rates, taxes, discounts, freight/loading, invoice variance, landed-cost view, posting status and payable link.  
**Submodule visibility key:** purchase.invoices.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Purchase Invoices workspace, supplier bill capture, 3-way PO/GRN matching & variance review | Intention: Capture supplier commercial bills and verify 3-way match against ordered and accepted quantities/rates. Covers listing branch supplier invoices, capturing bill numbers/dates/lines/attachments, matching against PO+GRN or direct purchase receipts, and flagging rate/quantity variances for review. | purchase.invoices.capture_supplier_invoice | Purchase / Purchase Invoices | Purchase; Suppliers; Purchase Orders; Goods Receiving; Administration; Planning; Purchase History | Supplier identity + bill evidence → local invoice draft | Proposed |
| Supplier invoice history | Intention: Present the canonical Purchase invoice detail/history from Suppliers without Supplier-side editing Covers: Posted/draft purchase invoices → authorized filtered view. | purchase.invoices.supplier_invoice_history | Purchase / Purchase Invoices | Suppliers / Supplier Credit & Ledger; Reports | Posted/draft purchase invoices → authorized filtered view | Proposed |
| Invoice GST/discount calculation, procurement freight/charges & landed-cost allocation | Intention: Compute accurate supplier invoice totals and allocate procurement-specific charges into item landed cost without double-booking general Expenses. Covers tax-inclusive/exclusive and discount calculations, capturing freight/loading charges, and allocating landed cost across received items. | purchase.invoices.capture_additional_charges | Purchase / Purchase Invoices | Reports; Administration; Expenses; Inventory | Item charges + verifiable invoice evidence → purchase cost basis | Proposed |
| Business tax defaults | Intention: Read Administrator-controlled tax settings. Covers: do not create another Purchase configuration owner (Locally approved policy → invoice calculation inputs). | admin.business_settings.tax_defaults | Administration / Business Settings | Purchase / Purchase Invoices; Sales | Locally approved policy → invoice calculation inputs | Proposed |
| Duplicate bill guard, authorization recheck & once-only supplier invoice payable posting | Intention: Lock approved supplier invoices and originate exactly one Credit & Dues payable event without re-adding Inventory stock. Covers blocking duplicate supplier bill numbers across retries, revalidating role/branch/match state, and committing the immutable posted invoice. | purchase.invoices.approve_and_post_invoice | Purchase / Purchase Invoices | Credit & Dues; Administration; Reports; Suppliers | Matched/approved local invoice → single payable event + audit | Proposed |
| Supplier balance readout | Intention: Display Credit-owned outstanding and due dates. Covers: do not calculate/pay supplier inside invoice editing (Posted payable and allocated adjustments/payments → read-only due). | credit.supplier_dues.supplier_outstanding | Credit & Dues / Customer Credits & Supplier Dues (provisional) | Purchase / Purchase Invoices; Suppliers | Posted payable and allocated adjustments/payments → read-only due | Future |
| Supplier payment handoff | Intention: Open Cash Handling's approved payment action. Covers: Purchase does not hold or settle payments (Posted invoice reference → Cash confirmed payment → Credit allocation). | cash.payments.make_supplier_payment | Cash Handling / Payments (provisional) | Purchase / Purchase Invoices; Suppliers; Credit & Dues | Posted invoice reference → Cash confirmed payment → Credit allocation | Future |

### 6. Purchase History

**Purpose:** Provide traceability for Purchase's own documents and approval decisions while leaving detailed metrics/export reports to Reports & Analytics and general security log policy to Administration.  
**Display items:** Filterable chronological records, document links, status timeline, approved changes, actor/action/time, reprint, adjustments and permitted owner-module handoffs.  
**Submodule visibility key:** purchase.history.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Purchase History register, search/filter, Request→PO→GRN→Invoice chain & status timeline | Intention: Trace complete end-to-end procurement document lineage within the active branch. Covers filtering historical procurement records by supplier/date/type/status, viewing the linked Request → Quote → PO → GRN → Invoice chain, and inspecting state transition timelines. | purchase.history.open | Purchase / Purchase History | Purchase; Administration; Suppliers; Inventory; Credit & Dues; Purchase Orders; Receiving; Invoices | Authorized branch context → document/event list | Proposed |
| Approval audit log, historical snapshot reprint, owner source drill-down & dispute referral | Intention: Audit procurement approvals, reproduce historical document snapshots, and route post-posting disputes safely. Covers viewing approver/amendment history, reprinting immutable PO/GRN/invoice snapshots, drilling down to Supplier/Inventory/Credit/Returns records, and raising correction referrals. | purchase.history.approval_history | Purchase / Purchase History | Employees; Administration; Purchase Orders; Goods Receiving; Purchase Invoices; Suppliers; Inventory; Credit & Dues; Returns; Invoices; Returns & Refunds | Purchase approvals/amendments → branch-scoped audit read | Proposed |
| Security activity log | Intention: Reuse Administration's canonical audit viewer where the actor has access. Covers: no second generic security log (Locally scoped audit trail → protected Admin viewer). | admin.access_security.audit_log_view | Administration / Access & Security | Purchase History; Administration | Locally scoped audit trail → protected Admin viewer | Proposed |
| Supplier credit note handoff | Intention: Show Returns-owned approved purchase return/credit note linked to an invoice, without duplicating returns/refunds Covers: Authorized return/credit event → Credit-owned payable adjustment once. | returns.damaged_items.supplier_credit_adjustment | Returns & Refunds / Damaged & Rejected Items (provisional) | Purchase History; Credit & Dues; Suppliers | Authorized return/credit event → Credit-owned payable adjustment once | Future |

## C. Cross-Module Dependency Matrix

The following rows are unique owner/consumer integration contracts, not permissions to implement the other modules. A consumer reuses exactly the owner's canonical key.

| Canonical Feature Key | Owner | Consumers | Expected Interaction |
| --- | --- | --- | --- |
| inventory.products.product_lookup | Inventory / Products | Purchase Planning, Orders, Goods Receiving | Reuse verified product identity and unit selector; cross-module selector integration is Proposed. |
| inventory.reorder_alerts.low_stock_summary | Inventory / Reorder & Alerts | Purchase Overview, Planning, Dashboard | Read existing low-stock assessment without creating a second algorithm. |
| inventory.stock_ledger.record_purchase_receipt | Inventory / Stock Ledger | Purchase Goods Receiving, Suppliers | Accepted GRN emits exactly one branch-local inbound stock event; Future Integration. |
| inventory.stock_ledger.record_purchase_return | Inventory / Stock Ledger | Returns & Refunds, Purchase History | Physically dispatched supplier return emits one outward movement; Future Integration. |
| inventory.products.cost_price | Inventory / Products | Purchase Invoices, Reports | Current local valuation price is reference only; posted invoice landed-cost snapshot stays distinct. |
| suppliers.supplier_directory.branch_eligibility | Suppliers / Supplier Directory | Purchase Planning, Orders, Invoices | Validate supplier choice within authorized branch scope, with no foreign supplier exposure. |
| suppliers.quotations_comparison.prepare_rfq | Suppliers / Quotations & Comparison | Purchase Planning | Reuse supplier-facing quote request, no Purchase quotation replica. |
| suppliers.quotations_comparison.price_comparison | Suppliers / Quotations & Comparison | Purchase Planning | Compare normalized offers, units and supplier terms. |
| suppliers.quotations_comparison.select_offer | Suppliers / Quotations & Comparison | Purchase Planning, Purchase Orders | Sourcing recommendation is input to Purchase approval, never an issued PO. |
| suppliers.purchase_coordination.record_acknowledgement | Suppliers / Purchase Coordination | Purchase Orders | Supplier response informs order review; only Purchase may amend/close order. |
| suppliers.purchase_coordination.delivery_commitment | Suppliers / Purchase Coordination | Purchase Orders, Goods Receiving | Commitment informs expected date; not stock receipt. |
| purchase.orders.create_purchase_order | Purchase / Purchase Orders | Suppliers / Quotations & Comparison, Purchase Planning | One authoritative PO creation service and permission gate. |
| purchase.orders.purchase_order_detail | Purchase / Purchase Orders | Suppliers / Purchase Coordination, History | Owner detail view, never duplicated Supplier-side PO editor. |
| purchase.orders.amend_or_cancel_order | Purchase / Purchase Orders | Suppliers / Purchase Coordination | Only Purchase validates order changes against accepted GRNs and invoices. |
| purchase.receipts.partial_receipt_status | Purchase / Goods Receiving | Suppliers / Purchase Coordination, Inventory | Status derives only from accepted receipt quantities. |
| purchase.invoices.supplier_invoice_history | Purchase / Purchase Invoices | Suppliers / Supplier Credit & Ledger, Reports | Read original supplier invoice facts without supplier-ledger duplication. |
| credit.supplier_dues.supplier_outstanding | Credit & Dues / Customer Credits & Supplier Dues (provisional) | Purchase Overview, Invoices, Suppliers | Credit owns outstanding and ageing; consumers display only; Future Integration. |
| credit.settlements.allocate_supplier_payment | Credit & Dues / Settlements (provisional) | Cash Handling, Suppliers, Purchase History | Confirmed payment allocated once by Credit; Future Integration. |
| cash.payments.make_supplier_payment | Cash Handling / Payments (provisional) | Purchase Invoices, Suppliers, Credit & Dues | Actual disbursement belongs to Cash, never Purchase; Future Integration. |
| returns.damaged_items.supplier_credit_adjustment | Returns & Refunds / Damaged & Rejected Items (provisional) | Purchase History, Suppliers, Credit & Dues | Approved supplier-return credit note adjusts payable once; Future Integration. |
| admin.business_settings.tax_defaults | Administration / Business Settings | Purchase Invoices, Sales | Read locally governed tax defaults; Purchase owns invoice-specific calculation. |
| admin.access_security.function_permission_policy | Administration / Access & Security | All Purchase submodules | Apply effective feature and role permissions to UI and direct operations; enforcement not verified. |
| admin.access_security.access_denied_feedback | Administration / Access & Security | All Purchase submodules | One access-denied/plan-upgrade message after fail-closed validation. |
| admin.access_security.audit_log_view | Administration / Access & Security | Purchase History | Reuse generic protected audit viewer; Purchase owns only its business event history. |
| branches.branch_management.branch_code_readonly | Branches / Branch Management | Purchase, Sales, Data Import | Display only activated branch identity; never provide a branch selector. |
| purchase.overview.branch_purchase_status | Purchase / Overview | Branches / Branch Performance | Read-only current-branch procurement status, not cross-branch reporting. |
| reports.overview.branch_reports_navigation | Reports & Analytics / Overview (provisional) | Purchase History, Dashboard | Navigate to separately owned detailed analytics when implemented; no Purchase analytics engine. |

### Cross-module boundary decisions

- **Suppliers:** Owns supplier profiles, catalogs, RFQs, quote comparisons, communications and delivery commitments; Purchase owns request approval, PO, receiving and invoice facts. Do not copy Supplier quotation rows or quote keys into Purchase.
- **Inventory & Stock:** Owns product/unit/category definitions, quantity valuation references and stock movements. Purchase GRN approval is a source document, not a second stock ledger. Accepted quantity is posted once by Inventory only.
- **Credit & Dues:** Owns supplier balances, due ageing, settlement allocation, disputes and write-offs. Purchase posted invoices originate payable events but cannot self-settle them. The dedicated Credit & Dues feature group may be synchronized separately; its complete owner catalog is not yet verified in the 15-folder repository snapshot.
- **Cash Handling:** Owns actual disbursement and payment evidence; payment claims or draft instructions must not be treated as settled invoices.
- **Returns & Refunds:** Owns supplier-return approval, dispatch, credit note/refund and Inventory outward trigger; Purchase may only link original receipt and invoice.
- **Expenses:** Owns general operating expenses. Freight/loading directly attributable to the purchase invoice remain Purchase costing inputs; avoid recording the same expense twice. Allocation/accounting boundary needs approval.
- **Reports & Analytics:** Owns detailed purchase trends, comparisons, exports, supplier performance and aggregated reporting. Purchase History provides document drilldown only.
- **Administration / Employees / Branches:** Administration governs role/plan access, centrally owned settings and audit; Employees owns staff identity; Branches owns only the activated branch identity/configuration. Purchase approvals consume these capabilities without another role system.
- **Dashboard / Orders & Tables / Sales:** May consume permitted read-only procurement or stock context. Customer orders and sales are separate workflows; no duplicate supplier purchase order business function.
- **Future Integration:** Manufacturing recipes/yield, supplier app stock feeds, bank reconciliation, comprehensive supplier credit notes, richer tax/legal document formats and a separate multi-branch management app all require explicit owner decisions. They are not part of the six Purchase tabs.

## D. Acceptance Criteria for Future Implementation

1. The effective module ID purchase comes from activated local app_modules. If purchase is 0, all Purchase navigational destinations and actions are hidden; a stale link or direct service call cannot proceed.
2. Each of the six submodule keys is independently checked against effective local feature configuration, and every canonical function key is checked with actor, plan, session and role. Enabled parent does not override disabled child. Missing or stale required policy fails closed with an appropriate access/upgrade message.
3. Only the device's active authorized branch_id can be read/written. No branch picker, all-branches report or other-branch supplier, staff, transaction, cash, payable or stock content appears in Purchase.
4. Every business action succeeds locally without a live hosting dependency. Approved sync retries are idempotent and cannot double-post invoices, receipts, supplier payments or Inventory movements.
5. Overview is fixed first. Other enabled tabs reuse shared UiSubModuleNavigation behavior. Disabled tabs cannot be reached via swipes, shortcuts, stored tab order or direct invocation.
6. Purchase Planning supports requests and authorization; quote comparison uses only Suppliers' canonical functions and validated Inventory units.
7. Approving a PO or recording a supplier dispatch changes neither Inventory quantity nor supplier payable.
8. A reviewed and accepted GRN contributes at most one Inventory-owned inward event. Draft/rejected lines contribute none; partial receipt leaves the correct remaining quantity.
9. A posted supplier invoice creates at most one payable-origin event, does not change stock, and retains tax, discount, landed-cost and matching snapshots. Duplicate supplier bills are detected before posting.
10. Direct Purchase is a PO-free path through the same receiving, invoice, costing, authorization and idempotency rules, not a shortcut around them.
11. Supplier settlement actions are delegated to Cash Handling and Credit & Dues. Supplier return stock-out/credit adjustment is delegated to Returns & Refunds and Inventory.
12. History supports immutable source traces, actor approvals, audit-safe correction referrals and historical reprints, while detailed analytics remain Reports-owned.
13. Resale, ingredient/raw material, packaging and consumable purchase types are distinguishable without duplicating the Inventory product master.
14. No new database/schema/API assumptions, folder layout, source files, feature configuration, platform-specific behavior or deployment is authorized by this specification.

## E. Open Decisions / Conflicts / Needs Verification

| ID | Item | State / required resolution |
| --- | --- | --- |
| NV-01 | Hosting feature-key catalog | Needs Verification: Confirm exact server-issued submodule/function codes and parent module mapping for purchase before assigning runtime privileges; this document does not modify catalog metadata. |
| NV-02 | Administration namespace inconsistency | Needs Verification: Existing module ID is administration, but Administration functional documents use admin.* canonical keys. Reconcile centrally before implementing Purchase permission integrations; do not silently rename shared keys. |
| NV-03 | Supplier-owned quotations | Resolved ownership: Supplier Functional Expectation owns RFQ, supplier quotation comparison and selected offers. Purchase Planning only consumes those keys. |
| NV-04 | Cross-module Purchase key naming | Resolved documentation choice: purchase.orders, purchase.receipts, purchase.invoices preserve keys already referenced by Suppliers and Branches documents; labels remain Purchase Orders, Goods Receiving and Purchase Invoices. Runtime catalog correspondence Needs Verification. |
| NV-05 | Credit & Dues folder and taxonomy | Needs Verification: Credit is discussed as a separate feature group but its finalized feature file, owner key set and runtime service were not available in the inspected 15 direct folders. credit.accounts.* and credit.settlements.* are provisional references only. |
| NV-06 | Cash/Returns/Reports detailed contracts | Needs Verification: Source directories have placeholders or no complete dedicated Functional Expectation on this branch; listed cross-owner keys are provisional until their owners approve them. |
| NV-07 | PO/GRN/invoice persistence and transactions | Needs Verification: No Purchase implementation exists yet. Draft/post/correction lifecycle, locking, duplicate source identifiers, concurrency and exact local persistence contracts require a separate planning and approval phase. No table structures are asserted here. |
| NV-08 | GRN-to-Inventory service integration | Needs Verification: Inventory has implemented stock-list/adjustment behavior, but accepted Purchase GRN stock-posting function is marked Future in its owner document; ensure one source-referenced event. |
| NV-09 | Purchase costing policy | Needs Verification: Approve treatment and allocation basis of freight, packaging, tax credits, exchange differences, rounding and general expense boundaries before financial implementation. |
| NV-10 | Approval limits and role matrix | Needs Verification: Define effective actions by Employee, Senior Employee, Manager, Owner and plan, including direct purchase, override and invoice mismatch approval. Do not hardcode unapproved limits. |
| NV-11 | PO/GRN/invoice print and attachments | Needs Verification: Confirm available platform printers, format, retention and local evidence security. Existing shared printer/WhatsApp experiments do not prove Purchase document output. |
| NV-12 | Supplier electronic exchange | Future Integration: supplier app stock/availability updates, acknowledgements and authenticated dispatch notifications require a separate authorized contract; they cannot auto-post stock or payment. |
| NV-13 | Revenue/return account overlap | Needs Verification: Handling purchases later returned, disputed invoices, partial credit notes and already allocated supplier payments requires owners' agreed reversal/idempotency workflow. |
| NV-14 | Shared tabs and runtime feature gates | Needs Verification: UiSubModuleNavigation is implemented, but Purchase tab wiring/order persistence and service-level per-function enforcement are not. |
| NV-15 | Project-history and cross-conversation coverage | Needs Verification: Relevant decisions were available through project conversation context and existing documents, but full independent transcripts and verified URLs for all other module chats could not be inspected; no URLs are invented. |

## F. Source References and Verification Scope

### Current repository — inspected on v1.0.1

- [Purchase folder (contains .gitkeep only)](https://github.com/mani-baskar/App_Kallah_POS/tree/v1.0.1/lib/features/purchase) — confirms the target exists; no Purchase page/service implementation.
- [Purchase.json](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/Data%20Inject/Modules/Purchase.json) — module identity purchase.
- [app.dart](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/app.dart) — activated module navigation and generic presentation.
- [app_database.dart](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/app_database.dart) — active-branch catalog/roster handling; implementation details inspected but no schema reproduced here.
- [app_data_provider.dart](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/app_data_provider.dart) — provider and existing supported preferences; no generic Purchase writer.
- [system_sync.dart](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/system_sync/system_sync.dart) — centrally managed module/feature/branch roster snapshot.
- [inventory_service.dart](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/inventory_service.dart) — current branch Inventory service, stock and alerts.
- [UiSubModuleNavigation](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/ui_kit/sub_module_navigation.dart) — shared tab/paging behavior; no Purchase integration.
- [Agent rules](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/AGENT_RULES.md) and [Project context](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/PROJECT_CONTEXT.md) — approval-first structure and current scope.

### Related module Functional Expectation documents — inspected

- [Suppliers](../suppliers/Functional%20Expectation.md) — Supplier master, quotations/comparison, coordination, and payment ownership boundaries.
- [Inventory & Stock](../inventory/Functional%20Expectation.md) — product lookup, stock ledger and accepted GRN contract.
- [Administration](../administration/Functional%20Expectation.md) — settings, import, permissions and audit ownership; admin namespace conflict.
- [Branches](../branches/Functional%20Expectation.md) — active branch isolation and purchase branch-status consumer.
- [Employees](../employees/Functional%20Expectation.md) — actor/staff identity and approval context.
- [Customers](../customers/Functional%20Expectation.md) — separation of Credit & Dues and owner-ledger interactions.

### Conversation decisions cross-referenced (topics; direct links unavailable)

- November 21, 2026: This Purchase Module Development discussion; the user rejected ten submodules and retained six, with no duplicate functionality.
- Earlier Purchase Management Level-3 discussion: Purchase order does not change stock; accepted GRN updates Inventory; posted invoice originates supplier payable but not stock; payments and purchase returns follow separate owner ledgers.
- Inventory & Stock: centralized source-referenced stock movements, product/unit master reuse, and branch-only stock scope.
- Suppliers: quotation/offer comparison and supplier coordination are Suppliers-owned, with Purchase-authorized PO handoff.
- Credit & Dues: independent supplier dues, allocation and settlement domain; separate synchronized feature group, with final namespace pending verification.
- Dashboard, Reports & Analytics, Employees, Branches and Administration: do not duplicate KPIs, detailed analytics, staffing, tenant-wide data or permission/access configuration inside Purchase.
- November 19–21, 2026 shared runtime: local SQLCipher SQLite; active authorized branch; local-first queue with sync; centrally synchronized module/feature availability and no cross-branch business data.

**Documentation coverage:** Six proposed Purchase submodules with per-function tables, a unique cross-module dependency matrix, acceptance criteria and explicit unresolved contracts. This file is the only approved change; it does not create, modify or authorize implementation of any other file.
