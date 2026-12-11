# KALLAH POS — Sales & Billing Module Functional Expectation

**Document type:** Functional expectation and feature-ownership contract (documentation only).
**Repository:** `mani-baskar/App_Kallah_POS`  
**Working branch:** `v1.0.1`  
**Module folder:** `lib/features/sales/`  
**Module identifier / proposed visibility namespace:** `sales`  
**Research snapshot:** 21 November 2026, current repository and available approved project discussions.

## A. Module Overview

**Module name:** Sales & Billing. **Purpose:** complete an authorized local sale quickly and safely, produce an accurate customer-facing bill, record sale-linked collections, preserve immutable invoice history, and import validated historical sales without duplicating Inventory, Customer, Credit, Orders or Cash Handling responsibilities.

**Short description:** An offline-first Android and Windows POS sales workspace using the device's activated and verified current branch. The application must not show, import, aggregate, edit or sync another branch's operational data. Hosting is limited to centrally managed configuration distribution, business synchronization and backup; local processing cannot depend on a successful network round trip.

**Total existing submodules: 7.** The current `SalesPage` contains seven stable tabs with Template 03 (`UiSubModuleStyle.iconLabelTabs`). The published tab IDs are `overview`, `billing`, `quotation`, `hold`, `history`, `payments`, and `import`. The application has local tab-order preference persistence (`ui.sales.tabs`); these UI tab IDs are **not** proof that corresponding `app_features` keys have been provisioned or enforced.

| # | Existing submodule | Current tab ID | Proposed submodule visibility key | Verified current page | Implementation baseline |
|---|---|---|---|---|---|
| 1 | Overview | `overview` | `sales.overview` | `sales_overview_page.dart` | Operational, bounded to recent local data |
| 2 | New Billing | `billing` | `sales.billing` | `sales_new_bill_page.dart` | Operational basic billing; advanced tax, permissions and pricing pending |
| 3 | Quotations & Orders | `quotation` | `sales.quotation` | `sales_quotation_orders_page.dart` | Placeholder only; durable quotation/proforma lifecycle not implemented |
| 4 | Hold & Recurring | `hold` | `sales.hold` | `sales_hold_recurring_page.dart` | Draft lifecycle implemented; recurring scheduler is placeholder |
| 5 | Bill History | `history` | `sales.history` | `sales_history_page.dart` | Basic posted history/PDF/Android WhatsApp implemented |
| 6 | Payments & Credit | `payments` | `sales.payments` | `sales_payments_page.dart` | Basic collection recording implemented; Credit ledger and noncash verification pending |
| 7 | Bulk Import | `import` | `sales.import` | `sales_bulk_import_page.dart` | Historical CSV/XLSX import/validation implemented, restricted to confirmed CASH records |

### Verification and status vocabulary

- **Implemented** means code for the described local UI or service was found in the inspected branch; it does **not** certify successful Flutter compilation, runtime behavior, payment settlement or centrally activated function-key enforcement.
- **Proposed** means an expected agreed or logical function for which the complete verified implementation or permission wiring is missing.
- **Future** means an advanced feature requiring later approval, shared-service integration, durable lifecycle design, external confirmation or another module's implementation.
- **Needs Verification** labels evidence or references that could not be independently established; it is not a fourth value in the per-function Status column.
- **Canonical namespace:** use `sales.<submodule>.<function>` for Sales-owned functions. `admin` is the verified Administration feature namespace, not the folder name `administration`. Shared consumer rows retain their actual owner's canonical key. The Sales tab labels and the documented keys below are a **proposed feature policy catalog**, not a claim that the current activated `app_features` rows already use these keys.

### Global visibility, authorization and lifecycle contract

1. **Module gate:** effective local SQLite `app_modules` visibility `sales = 0` hides the module and every route, shortcut and action; `sales = 1` allows evaluation of lower-level gates, never universal access.
2. **Submodule gate:** `sales.<submodule> = 0` hides the tab, deep link, quick action, swipe destination and dependent content; `1` only permits individual function evaluation.
3. **Function gate:** every canonical function key set to `0` hides/disables all its buttons, menus, options, charts, actions and direct entry points, across every consumer; a `1` still requires valid role, plan, device, branch, actor and transaction-level checks.
4. **Fail closed:** a direct method invocation must reject a hidden/unauthorized operation and show a clear access restriction or plan-upgrade path where relevant. A client-side hidden button alone is not security.
5. **Current gap:** `SalesService` checks a verified activated branch/device and enabled Sales module for local database operations, but consistent per-submodule/per-function and all-role/plan action enforcement has **not** been verified as implemented in Sales UI and service. This document defines the required future behavior; it does not silently attribute it to current code.
6. **One authorized branch:** all sales, customer references, payment claims, historical imports, stock effects, PDF/history filters, staff attribution, totals and sync envelopes must resolve the device's activated `branch_id` (and tenant binding) locally. No all-branches filter, cross-branch ranking, comparison, shared operations view or unauthorized branch-switching is allowed.
7. **Offline integrity:** checkout, held draft, local CASH receipt, pending noncash claim and historical import must work against encrypted local SQLite only. Local durable transactions precede any asynchronous sync. Replays, retries, double taps and cross-device conflicts must not double-post money or stock.
8. **Immutability:** a posted sale is not edited as a draft; corrections belong to Returns & Refunds and auditable correction/adjustment workflows. Every prior invoice amount and item description remains a transaction snapshot.
9. **Single owner:** Sales owns invoice origination and sale-linked collection recording; Inventory owns product master/stock ledger contracts; Customers owns customer profile; Orders owns tables, KOT and running orders; Credit owns authoritative receivables/ageing/reminders/allocations; Cash Handling owns drawer/session reconciliation; Admin owns shared settings and import security; Reports owns long-period analysis.
10. **Data governance:** timestamps and monetary values must be interpreted consistently for the business locale; amounts use integer paise and quantities thousandths in the current implementation. No schema, hosting SQL or database migration design is specified by this document.

## B. Submodule Functional Tables

### 1. Overview

**Purpose:** Present local, read-only sales entry points and a bounded current-branch summary; detailed analytics and global dashboard customization stay with their owning modules.  
**Display items:** Today's sales amount, today's posted bill count, confirmed collection (recent), outstanding (recent), recent posted invoices, New Bill, Held Bills, and Bill History shortcuts.  
**Submodule visibility key:** `sales.overview` (**Proposed effective feature key; catalog and enforcement Needs Verification**). If it is `0`, its tab and every linked entry point must be hidden/disabled; direct invocation must fail closed.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Sales overview workspace, recent bills/collections & permission-gated billing shortcuts | Intention: Present the active-branch Sales landing summary and fast navigation to New Billing, Held Bills, and Bill History. Covers loading the local SalesSnapshot, displaying recent confirmed collections and the latest eight posted bills, and filtering KPI tiles and shortcuts by local feature/role permissions. | `sales.overview.open` | Sales & Billing / Overview | Sales; Dashboard; Sales Overview; Cash Handling; Bill History; Overview; New Billing; Hold & Recurring; Administration | SalesPage loads a branch-limited SalesSnapshot and presents SalesOverviewPage. | Implemented |
| Today's posted sales | Intention: Display monetary value of posted sales within the current IST business day. Covers: exclude drafts and voids (SalesSnapshot.todayTotal uses local posted invoice data; current 500-row snapshot may undercount busy days). | `sales.overview.today_posted_sales` | Sales & Billing / Overview | Sales Overview; Dashboard; Reports | SalesSnapshot.todayTotal uses local posted invoice data; current 500-row snapshot may undercount busy days. | Implemented |
| Today's bill count | Intention: Count posted invoices for the current IST day, excluding drafts Covers: SalesSnapshot.todayCount derives from the local posted snapshot; limited to the last 500 loaded bills. | `sales.overview.today_posted_bill_count` | Sales & Billing / Overview | Sales Overview; Dashboard | SalesSnapshot.todayCount derives from the local posted snapshot; limited to the last 500 loaded bills. | Implemented |
| Recent unpaid amount | Intention: Show a provisional unpaid amount on recently loaded posted bills. Covers: never present it as an authoritative Credit ledger or due-ageing figure (Posted bill totals minus confirmed local payments produce a bounded provisional indicator). | `sales.overview.recent_unpaid_amount` | Sales & Billing / Overview | Sales Overview; Credit & Dues; Dashboard | Posted bill totals minus confirmed local payments produce a bounded provisional indicator. | Implemented |
| Complete period aggregation | Intention: Offer accurate date-range totals beyond the recent-list limit, with approved date and timezone handling Covers: Branch-scoped local aggregation computes full-period values without loading every invoice. | `sales.overview.accurate_period_totals` | Sales & Billing / Overview | Sales Overview; Reports; Dashboard | Branch-scoped local aggregation computes full-period values without loading every invoice. | Proposed |
| Payment-method summary link | Intention: Display concise current-branch payment composition only as a link or summary. Covers: leave detailed reports to Reports (Sales-linked payment aggregates -> summary, drill-down to authorized owner). | `sales.overview.payment_method_summary_link` | Sales & Billing / Overview | Overview; Payments & Credit; Reports | Sales-linked payment aggregates -> summary, drill-down to authorized owner. | Proposed |

### 2. New Billing

**Purpose:** Execute a fast, auditable retail, wholesale or service sale from product selection through draft or posted invoice and local sale-linked collection, without duplicating Inventory or Customers masters.  
**Display items:** Product/code/barcode search, sellable products, cart, quantity editor, customer selector, subtotal/discount/payable, Cash/UPI/Split/Credit choices, Post Bill, Hold Bill, error notices.  
**Submodule visibility key:** `sales.billing` (**Proposed effective feature key; catalog and enforcement Needs Verification**). If it is `0`, its tab and every linked entry point must be hidden/disabled; direct invocation must fail closed.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| New Billing workspace, sellable branch catalog, name/code search & barcode/scanner entry | Intention: Provide fast product discovery and barcode lookup for active-branch checkout. Covers opening New Billing (new or resumed draft), displaying branch-priced sellable products/services, filtering by name/code/barcode substring, adding items on exact code/barcode entry, and accepting camera/hardware scanner input. | `sales.billing.open` | Sales & Billing / New Billing | Sales; Orders; Dashboard; New Billing; Inventory | SalesPage passes SalesService, snapshot and optional draft ID to SalesNewBillPage. | Implemented |
| Cart line assembly, whole/fractional quantity editing, branch price snapshot & payable preview | Intention: Manage in-memory billing cart quantities and deterministic fixed-point monetary totals before posting. Covers adding items, incrementing/decrementing or entering up to 3-decimal fractional quantities, applying current branch selling prices, computing paise-accurate line subtotals, and previewing net payable amounts. | `sales.billing.add_cart_item` | Sales & Billing / New Billing | New Billing; Inventory; Bill History | Selected item ID -> in-memory cart quantity, without financial or inventory writes. | Implemented |
| Unit and price master contract | Intention: Use Inventory-owned product identity, unit and barcode definitions as the canonical selection source, rather than a second master Covers: Shared Inventory product lookup is the target; current SalesService performs its own branch-filtered read. | `inventory.products.product_lookup` | Inventory & Stock / Products | New Billing; Inventory; Purchase; Orders | Shared Inventory product lookup is the target; current SalesService performs its own branch-filtered read. | Proposed |
| Branch customer selector & walk-in immediate checkout option | Intention: Associate an eligible active-branch customer with a bill or allow walk-in checkout for immediate sales. Covers selecting a verified branch customer profile (without duplicating Customer master creation) or proceeding as walk-in for non-credit sales. | `sales.billing.select_existing_customer` | Sales & Billing / New Billing | New Billing; Customers | SalesService.customers and _customer validate local party eligibility before save. | Implemented |
| Customer identity search handoff | Intention: Reuse the Customers-owned richer name/phone lookup when available. Covers: never define a duplicate Sales customer-search key (Customer directory selection -> permitted identity reference -> Sales bill). | `customers.customer_directory.name_and_phone_search` | Customers / Customer Directory | New Billing; Customers; Orders | Customer directory selection -> permitted identity reference -> Sales bill. | Proposed |
| Bill/offer discounts, retail/wholesale price tiers & GST tax-inclusive/exclusive calculation | Intention: Apply authorized discounts, customer price tiers, and GST/tax calculations to the invoice snapshot. Covers nonnegative bill discount distribution, role-capped promotional/coupon discounts, retail/wholesale tier selection, and CGST/SGST/IGST inclusive/exclusive tax rounding. | `sales.billing.apply_bill_discount` | Sales & Billing / New Billing | New Billing; Customers; Administration; Reports; Inventory | Discount input -> line reductions -> fixed-point final amount. | Implemented |
| Immediate tender checkout: Confirmed Cash, Pending manual UPI & Split Cash/UPI | Intention: Record sale-linked payment tenders at checkout with strict separation between confirmed physical cash and pending digital claims. Covers atomic confirmed CASH checkout, pending manual UPI checkout (awaiting verification), and validated Split Cash+UPI checkout not exceeding bill total. | `sales.billing.checkout_cash` | Sales & Billing / New Billing | New Billing; Payments & Credit; Cash Handling | Post Bill -> sale-linked payment within the atomic local transaction. | Implemented |
| Credit bill initiation | Intention: Post an allowed invoice with no initial collection. Covers: link approved customer credit and limits when that owning module exists (CREDIT UI currently creates unpaid posted invoice; future Credit policy must validate debtor eligibility and terms). | `sales.billing.create_credit_bill` | Sales & Billing / New Billing | New Billing; Credit & Dues; Customers | CREDIT UI currently creates unpaid posted invoice; future Credit policy must validate debtor eligibility and terms. | Implemented |
| Hold draft or post immutable invoice with stock check, unique bill number, staff ref & auth guard | Intention: Persist either an unposted DRAFT bill or an immutable POSTED tax invoice in one atomic local transaction. Covers holding drafts without stock/payment effects, validating role/plan permissions and on-hand product stock before posting (allowing non-stock service lines), generating branch-unique invoice numbers, and recording salesperson attribution. | `sales.billing.post_bill` | Sales & Billing / New Billing | New Billing; Hold & Recurring; Bill History; Reports; Inventory; Administration; Branches; Employees | SalesService.saveBill(post:true) -> one local transaction; no remote dependency. | Implemented |
| Canonical stock-out handoff | Intention: Move to Inventory-owned once-only sale stock event contract without creating a second stock ledger Covers: Current SalesService writes stock movement in the sale transaction; future shared Inventory contract must preserve atomicity. | `inventory.stock_ledger.record_sale_post` | Inventory & Stock / Stock Ledger | New Billing; Inventory; Returns | Current SalesService writes stock movement in the sale transaction; future shared Inventory contract must preserve atomicity. | Proposed |

### 3. Quotations & Orders

**Purpose:** Own prospective Sales offers and proforma-to-invoice conversion while consuming Orders-owned live orders; never recognize revenue or stock changes at quotation stage.  
**Display items:** Quotation/Estimate, Proforma Invoice, Sales Order Conversion cards, and a clearly labelled unavailable-for-saving notice.  
**Submodule visibility key:** `sales.quotation` (**Proposed effective feature key; catalog and enforcement Needs Verification**). If it is `0`, its tab and every linked entry point must be hidden/disabled; direct invocation must fail closed.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Quotation & proforma workspace: create, revise/expire, issue proforma & share PDF/WhatsApp | Intention: Manage non-posting customer price estimates and pre-payment proforma documents. Covers opening the Quotations tab, drafting and revising time-limited quotes, issuing proforma invoices (with zero stock or revenue posting), and sharing clearly labeled estimate PDFs/messages. | `sales.quotation.create_quotation` | Sales & Billing / Quotations & Orders | Sales; Orders; Customers | Local eligible items/customer -> quotation draft -> later approval/conversion. | Proposed |
| Prospective sales-order intake, fulfillment tracking & once-only proforma/order-to-invoice conversion | Intention: Convert approved quotations, proformas, or prospective retail sales orders into a posted Sales invoice exactly once. Covers capturing future-delivery sales orders, tracking fulfillment readiness, revalidating current stock/prices/permissions at conversion, and blocking duplicate invoicing. | `sales.quotation.convert_proforma_to_invoice` | Sales & Billing / Quotations & Orders | New Billing; Bill History; Credit & Dues; Sales; Orders; Customers; Reports | Proforma -> SalesService checkout with source reference and idempotency; no automatic historical overwrite. | Future |
| Live order handoff | Intention: Consume the existing Orders-owned send-to-billing workflow instead of creating another order conversion engine Covers: Orders OPEN order -> existing held Sales DRAFT path; cross-tab UX and final checkout remain subject to review. | `orders.live_orders.send_to_billing` | Orders & Tables / Live Orders | Orders / Live Orders; Sales / Hold & Recurring | Orders OPEN order -> existing held Sales DRAFT path; cross-tab UX and final checkout remain subject to review. | Implemented |

### 4. Hold & Recurring

**Purpose:** Manage unposted Sales drafts safely and expose recurring billing as an unimplemented future capability, distinct from Orders' live-order hold.  
**Display items:** Held bill count/list, bill reference and value, Resume, Void Draft confirmation, recurring billing setup notice.  
**Submodule visibility key:** `sales.hold` (**Proposed effective feature key; catalog and enforcement Needs Verification**). If it is `0`, its tab and every linked entry point must be hidden/disabled; direct invocation must fail closed.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Held DRAFT bills workspace: list, resume to cart, conflict recheck, post or void draft | Intention: Manage unposted held Sales drafts (including Orders-origin billing drafts) through resumption, posting, or voiding. Covers listing branch DRAFT bills, restoring cart lines/discounts/customer in New Billing, checking for stale draft conflicts or stock/price changes, posting the resumed bill, or voiding the draft with confirmation. | `sales.hold.resume_held_bill` | Sales & Billing / Hold & Recurring | Hold & Recurring; Overview; New Billing; Sync | Resume callback -> SalesPage selects billing tab and draft ID -> SalesService.billLines. | Implemented |
| Recurring invoice schedule setup, idempotent cycle generation & pause/skip controls | Intention: Govern repeat customer subscription/recurring billing schedules safely offline. Covers displaying current placeholder notice, defining consented daily/weekly/monthly schedules, generating at most one draft/posted invoice per cycle with authorization, and pausing or skipping future occurrences. | `sales.hold.create_recurring_schedule` | Sales & Billing / Hold & Recurring | Hold & Recurring; Customers; Credit & Dues; Payments & Credit; Sync | Approved local schedule -> explicit eligible next-run transaction. | Future |

### 5. Bill History

**Purpose:** Provide immutable, current-branch invoice access and customer-facing document outputs while delegating returns/refunds and advanced reporting to their owners.  
**Display items:** Posted invoice list, number search, detail bottom sheet, item snapshots, amount/confirmed collection, Save PDF, WhatsApp PDF.  
**Submodule visibility key:** `sales.history` (**Proposed effective feature key; catalog and enforcement Needs Verification**). If it is `0`, its tab and every linked entry point must be hidden/disabled; direct invocation must fail closed.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Bill History workspace, immutable invoice line snapshots, confirmed-paid display & search/filters | Intention: Provide immutable access to posted active-branch sales invoices and their historical line/payment snapshots. Covers browsing posted bills, searching by invoice number or filtering by date/status/method/amount, previewing original saved item names/rates/taxes, and displaying confirmed paid amounts. | `sales.history.preserve_invoice_snapshot` | Sales & Billing / Bill History | Sales; Customers; Returns; Bill History; Reports; Payments & Credit | SalesService.saveBill commits line snapshots; later product rename must not rewrite bill history. | Implemented |
| Invoice PDF generation, local save, Android WhatsApp PDF share, Windows fallback & receipt reprint | Intention: Generate, print, save, and share customer invoice documents from immutable posted snapshots. Covers building the invoice PDF, saving via FilePicker on Android/Windows, launching free user-controlled Android WhatsApp PDF share (with clipboard caption fallback), and printing/reprinting via branch printer profiles. | `sales.history.share_whatsapp_pdf` | Sales & Billing / Bill History | Bill History; Customers; Windows; Android; Administration; Branches | PDF bytes -> existing WhatsAppShare.shareAttachment -> external app; user presses Send. | Implemented |
| Customer purchase history filter | Intention: Open posted invoices filtered to the selected eligible current-branch customer. Covers: reuse Customers-owned identity (Customer ID + branch guard -> Sales invoice list; separate customer drill-down not yet wired). | `sales.history.customer_purchase_history` | Sales & Billing / Bill History | Customers / Customer Directory; Bill History | Customer ID + branch guard -> Sales invoice list; separate customer drill-down not yet wired. | Proposed |
| Compact WhatsApp text invoice styles (Number/Box Table) & image/digital receipt share | Intention: Format posted invoice snapshots into compact phone-friendly WhatsApp text tables or receipt images for manual customer sharing. Covers Number Table and Box Table text formatting, optional receipt image rendering, and recipient review before user-triggered Send. | `sales.history.share_text_invoice` | Sales & Billing / Bill History | Bill History; Customers | Immutable bill snapshots -> phone-friendly text formatting -> user-controlled WhatsApp draft. | Proposed |
| Return/refund handoff | Intention: Open Returns & Refunds with an authorized original invoice reference. Covers: do not edit posted invoice totals here (Selected posted invoice -> Returns-owned validation and return workflow). | `sales.history.open_returns_for_invoice` | Sales & Billing / Bill History | Bill History; Returns & Refunds | Selected posted invoice -> Returns-owned validation and return workflow. | Future |

### 6. Payments & Credit

**Purpose:** Record invoice-linked collections and preview confirmed-unpaid amounts while Credit & Dues owns the authoritative receivables ledger, allocation, reminders and ageing; Cash Handling owns drawer reconciliation.  
**Display items:** Recent outstanding amount, posted unpaid invoice list, Collect dialog, cash/UPI/card/bank selector, amount input, Record button, and status explanation.  
**Submodule visibility key:** `sales.payments` (**Proposed effective feature key; catalog and enforcement Needs Verification**). If it is `0`, its tab and every linked entry point must be hidden/disabled; direct invocation must fail closed.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Payments workspace, unpaid invoice list, confirmed cash collection, overpayment guard & payment log | Intention: Record confirmed cash collections against unpaid posted branch invoices and inspect invoice payment events. Covers listing unpaid bills and bounded recent due totals, validating role/plan collection permissions, capping new payments to remaining unpaid balance, posting confirmed sale-linked CASH receipts, and viewing payment history. | `sales.payments.record_cash_collection` | Sales & Billing / Payments & Credit | Sales; Credit & Dues; Cash Handling; Payments & Credit; Customers; Overview; Bill History; Administration | SalesService.collect -> local sale-linked payment within transaction. | Implemented |
| Pending noncash (UPI/card/bank) collection claim & advance deposit allocation handoff | Intention: Capture unverified digital payment claims without inflating physical cash and link customer advance allocations. Covers recording UPI/card/bank collection intents as PENDING until verified and delegating customer advance deposit offsets to Credit/Cash. | `sales.payments.record_pending_non_cash` | Sales & Billing / Payments & Credit | Payments & Credit; Cash Handling; Credit & Dues | Payment dialog -> SalesService.collect -> noncash pending record. | Implemented |
| Noncash payment verification | Intention: Confirm, fail or cancel a pending UPI/card/bank claim only from credible authorized evidence and prevent duplicate confirmation Covers: Pending payment + verified reference/evidence -> controlled locally durable status. | `sales.payments.verify_external_payment` | Sales & Billing / Payments & Credit | Payments & Credit; Cash Handling | Pending payment + verified reference/evidence -> controlled locally durable status. | Future |
| Authoritative customer due balance | Intention: Read a Credit-owned invoice-allocated customer outstanding figure rather than adding a second Sales ledger Covers: Credit-owned local current-branch ledger -> read-only amount and permission-filtered drill-down. | `credit.accounts.customer_outstanding` | Credit & Dues / Customer Credits & Supplier Dues (provisional) | Payments & Credit; Customers; Dashboard | Credit-owned local current-branch ledger -> read-only amount and permission-filtered drill-down. | Future |
| Customer credit limit check | Intention: Before a credit checkout, consume Credit-owned customer limit/eligibility instead of defining limits in Sales Covers: Credit policy -> checkout eligibility, with explicit deny/upgrade when unavailable. | `credit.accounts.customer_credit_limit` | Credit & Dues / Customer Credits & Supplier Dues (provisional) | New Billing; Payments & Credit; Customers | Credit policy -> checkout eligibility, with explicit deny/upgrade when unavailable. | Future |
| Customer due reminders | Intention: Delegate formal debt collection intent, statement allocation and follow-up to Credit. Covers: Sales can display linked invoice (Credit workflow -> verified collection -> Cash/payment execution -> Credit allocation). | `credit.collections.record_customer_collection` | Credit & Dues / Collections (provisional) | Payments & Credit; Customers; Cash Handling | Credit workflow -> verified collection -> Cash/payment execution -> Credit allocation. | Future |
| Cash drawer integration | Intention: Connect confirmed sale cash intake to Cash Handling's single register/drawer and shift reconciliation when approved Covers: Confirmed sale payment reference -> Cash-owned drawer session and reconciliation. | `cash.payments.record_sale_collection` | Cash Handling / Payments (key Needs Verification) | Payments & Credit; Cash Handling | Confirmed sale payment reference -> Cash-owned drawer session and reconciliation. | Future |

### 7. Bulk Import

**Purpose:** Safely import historical posted sales and eligible confirmed cash collections through the existing Administration parser/role-check foundation; never double-deplete current stock.  
**Display items:** Sales History CSV sample, CSV/XLSX file picker, upload/validate, size/row/error summary, first-four-line preview, confirm import, progress and rollback feedback.  
**Submodule visibility key:** `sales.import` (**Proposed effective feature key; catalog and enforcement Needs Verification**). If it is `0`, its tab and every linked entry point must be hidden/disabled; direct invocation must fail closed.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Historical Sales CSV/XLSX bulk import: sample, validation, preview & atomic stock-safe commit | Intention: Import validated historical posted sales and confirmed CASH collections into the active branch without depleting current physical stock. Covers downloading the Sales History CSV sample, picking CSV/XLSX files (12 MB / 10,000-line cap), validating headers/dates/fixed-point amounts/existing branch customers, rejecting duplicate invoice numbers or unverified noncash claims, previewing errors, and committing atomically with rollback. | `sales.import.confirm_local_history_import` | Sales & Billing / Bulk Import | Sales; Administration; Bulk Import; Customers; Inventory; Bill History; Payments & Credit; Cash Handling | SalesService.importHistory groups lines by invoice -> local invoice/line/payment entries -> confirmation result. | Implemented |
| Import access check | Intention: Reuse activated local Owner/Manager device/user mapping and synced plan policy check. Covers: deny without a trusted cached authorization (DataImportService.accessError -> local policy and actor/branch validation; no remote check). | `admin.data_management.verify_import_access` | Administration / Data Management | Bulk Import; Administration; Inventory | DataImportService.accessError -> local policy and actor/branch validation; no remote check. | Implemented |
| Dry-run import exception report export & historical payment/refund reconciliation | Intention: Export line-level historical import validation errors and reconcile complex past payments or refunds safely. Covers downloading dry-run rejection reports for correction and reconciling historical partial/noncash payments with Credit, Cash, and Returns. | `sales.import.reconcile_imported_payments` | Sales & Billing / Bulk Import | Bulk Import; Credit & Dues; Returns; Cash; Reports | Future verified source reconciliation -> correct collection/adjustment without duplicate ledger entries. | Future |

## C. Cross-Module Dependency Matrix

These are owner-to-consumer contracts, **not** additional Sales function definitions. Reusing a function does not create a consumer-specific alias. Provisional external keys must be confirmed with their owning modules before feature catalog activation.

| Function key | Owner | Consumers | Expected interaction |
|---|---|---|---|
| `sales.billing.post_bill` | Sales / New Billing | Inventory; Reports; Bill History; Dashboard | Posted branch-local invoice becomes the immutable sales fact; consumers read references without re-posting. |
| `inventory.products.product_lookup` | Inventory / Products | Sales Billing; Orders; Purchase; Suppliers | Consume one product/unit/barcode master; Sales current branch read is transitional. |
| `inventory.stock_ledger.record_sale_post` | Inventory / Stock Ledger | Sales Billing; Returns | Future canonical stock-out contract; current SalesService writes a sale-linked movement atomically. |
| `sales.billing.select_existing_customer` | Sales / New Billing | Customers / Directory; Orders | Only customer selection link inside billing; customer identity lifecycle stays in Customers. |
| `customers.customer_directory.name_and_phone_search` | Customers / Customer Directory | Sales Billing; Orders | Future richer customer lookup, no duplicate Sales directory. |
| `sales.billing.create_credit_bill` | Sales / New Billing | Credit & Dues; Customers | Sales owns unpaid invoice origination; Credit owns loan/dues policy and follow-up. |
| `credit.accounts.customer_outstanding` | Credit & Dues / Customer Credits & Supplier Dues (provisional) | Sales Payments; Customers; Dashboard; Reports | Once approved, replace interim Sales recent-unpaid display as authoritative receivables source. |
| `credit.accounts.customer_credit_limit` | Credit & Dues / Customer Credits & Supplier Dues (provisional) | Sales New Billing; Customers | Validate credit eligibility/limits before unpaid invoice checkout. |
| `credit.collections.record_customer_collection` | Credit & Dues / Collections (provisional) | Sales Payments; Customers; Cash Handling | Credit owns settlement intent and allocation, Cash executes verified collection. |
| `sales.payments.record_cash_collection` | Sales / Payments & Credit | Cash Handling; Credit & Dues; Reports | Invoice-linked cash collection record; future Cash register consumes one stable payment reference. |
| `cash.payments.record_sale_collection` | Cash Handling / Payments (provisional) | Sales Payments; Cash Handling | Future drawer/session posting and cash reconciliation; exact key requires owner review. |
| `orders.live_orders.send_to_billing` | Orders / Live Orders | Sales Hold; Sales Billing; Kitchen | Existing Orders-owned OPEN-to-DRAFT handoff; Sales owns final invoice/collection/stock. |
| `sales.quotation.convert_proforma_to_invoice` | Sales / Quotations & Orders | Sales Billing; Customers; Credit | Future once-only quotation/proforma conversion, no early revenue or stock. |
| `sales.hold.resume_held_bill` | Sales / Hold & Recurring | Orders / Live Orders; Sales Billing | Open one stored Sales draft; Orders has a distinct operational hold. |
| `sales.history.customer_purchase_history` | Sales / Bill History | Customers / Customer Directory | Future customer-scoped invoice view, not a Customers-owned billing engine. |
| `sales.history.open_returns_for_invoice` | Sales / Bill History | Returns & Refunds | Only passes the source sale reference; Returns owns return/refund approvals and stock reversal. |
| `sales.history.share_whatsapp_pdf` | Sales / Bill History | Customers / Communication; Shared WhatsApp helper | Reuse direct Android attachment handoff; user remains responsible for Send. |
| `admin.business_settings.tax_defaults` | Administration / Business Settings | Sales Billing; Purchase | Admin configures approved defaults; Sales/Purchase calculate their document taxes. |
| `admin.business_settings.invoice_numbering` | Administration / Business Settings | Sales Billing; Returns | Admin owns numbering settings; Sales owns creating unique sale identifiers. |
| `admin.business_settings.receipt_template` | Administration / Business Settings | Sales History; Branches | Settings feed rendering only; posted invoice contents are not rewritten. |
| `admin.business_settings.printer_setup` | Administration / Business Settings | Sales History; Orders | Future print destination from shared config, not a parallel print engine. |
| `admin.data_management.verify_import_access` | Administration / Data Management | Sales Bulk Import; Inventory | Reuse existing Owner/Manager permission policy, fail closed. |
| `sales.import.confirm_local_history_import` | Sales / Bulk Import | Administration Data Management; Reports | Sales owns historical sales commits; Admin owns generic import tooling only. |
| `branches.branch_configuration.invoice_prefix` | Branches / Branch Configuration | Sales Billing | Pass current-branch prefix preference to Sales-owned reference generator. |
| `branches.branch_configuration.allowed_payment_methods` | Branches / Branch Configuration | Sales Billing; Cash Handling | Show only branch-permitted tenders once the policy exists. |
| `employees.incentives_performance.sales_attribution_review` | Employees / Incentives & Performance | Sales Billing; Orders; Reports | Employee role owns commission attribution review; Sales only provides source transaction facts. |
| `employees.incentives_performance.commission_calculation` | Employees / Incentives & Performance | Sales Billing; Employees Payroll; Reports | Compute commission from eligible sale facts without another sales ledger. |
| `reports.overview.branch_reports_navigation` | Reports & Analytics / Overview | Sales Overview; Bill History | Future detailed historical reports/export, branch-only; do not duplicate Overview widgets. |
| `dashboard.overview.branch_sales_kpi` | Dashboard / Overview | Sales Overview; Branches / Performance | Dashboard displays approved branch KPI; sales facts originate in Sales without cross-branch comparisons. |

### Cross-module ownership and Future Integration

- **Inventory & Stock:** Sales reads current-branch product/price/availability, and product-stock effects must ultimately use the shared `inventory.stock_ledger.record_sale_post` once-only contract. The current `SalesService.saveBill` directly writes a sale-linked local stock event; this is an existing implementation, not a fully integrated Inventory-owned callable contract.
- **Orders & Tables:** `orders.live_orders.send_to_billing` owns sending an OPEN operational order to a held Sales DRAFT; Sales owns posting the resulting bill. Orders owns order state, table allocation, kitchen/KOT, and preparation; Sales must never duplicate those processes.
- **Customers:** customer search, identity, tax profile, groups and consent stay in Customers; Sales accepts an eligible customer ID and owns customer-filtered invoice history. Future credit eligibility is Credit-owned.
- **Credit & Dues:** Sales' CREDIT choice currently means a posted invoice with no immediate recorded payment. Full debtor terms, limits, due dates, reminders, ageing, allocation and owner-approved settlements are **not** implemented by that choice and remain Credit-owned Future Integration.
- **Cash Handling:** Sales currently records invoice-linked CASH collections and pending noncash claims; Cash Handling later owns drawer count, open/close, staff cash custody, payment method reconciliation and payment execution without a second invoice.
- **Returns & Refunds:** invoice history may provide a source link only; Returns owns item eligibility, approved return, refund, store-credit policy and Inventory reversal. Historical invoice totals must not be rewritten.
- **Administration and Branches:** policy, import authorization, invoice numbering defaults, receipt templates, printer profile, tax defaults, branch branding and permitted tender settings are consumer configuration. They do not confer permission to create invoice postings or to change another branch.
- **Employees:** Sales supplies eligible immutable invoice/actor facts; Employees owns salesperson commission rules, targets, bonus, payroll and incentive adjustment when an item is returned.
- **Purchase / Suppliers:** procurement, supplier quotation, supplier stock dispatch, purchasing dues and supplier payment acceptance are not Sales functions. Any retailer-to-retailer invoice/stock integration is future cross-business communication with explicit authentication and receiving approval; never auto-import another branch's operational data.
- **Dashboard / Reports & Analytics:** Dashboard owns high-level current-branch KPI/privacy presentation; Sales Overview contains only bounded operational counters. Reports owns full-date analysis, exports and trends and does not create/modify invoices.
- **SystemSync / SyncEngine:** central module/feature policy distribution is distinct from business record synchronization. Consumer services must read effective local permissions; neither transport may enable another branch's data visibility or turn a pending payment into confirmed evidence.

## D. Acceptance Criteria and Verification Cases

1. Module, submodule and function flags effective at `0` remove every visible entry point and reject direct callbacks/services, including disabled tabs, deep links, keyboard shortcuts, side menus, scans and share actions.
2. Active tenant, branch_id and device must be validated for every read/write; deliberate another-branch invoice/customer/payment IDs must produce no data and no mutation.
3. A fast cash sale creates one posted invoice with accurate line snapshots and one eligible sale-linked collection; posting stock-controlled products reduces only the active branch stock once.
4. A service sale creates no physical stock movement; insufficient product stock rejects the entire checkout rather than saving a partial bill.
5. Decimal unit quantities and monetary rounding remain consistent between cart, posted invoice, PDF and reports; invalid, negative or oversized quantities/amounts are rejected.
6. Hold a draft without stock or payment postings; resume and post it once. Voiding a draft cannot void a posted invoice or delete its audit trail.
7. UPI/card/bank claims remain PENDING until verified; an amount already pending cannot be used to overcollect on a later payment entry. Confirmation requires separately approved trusted evidence.
8. CREDIT checkout must not be equated to verified credit eligibility. When Credit-owned controls exist, eligible customer, limit, period and permissions must pass before posting.
9. Historical import checks file structure, permitted role, duplicate invoice numbers, current-branch customer and product resolution, quantity/amount/date consistency, and transactional rollback.
10. Historical import never changes today's physical stock; duplicate/retried imports do not create repeated posted bills.
11. Only verified historical CASH can be imported as confirmed using the current workflow; unsupported noncash historical data is rejected or reconciled in an approved future process.
12. PDF is built from the original posted invoice snapshot. Android WhatsApp opens a user-controlled share draft; Windows saves locally and does not claim direct WhatsApp support.
13. Quotation/proforma/recurring tabs cannot create a fake posted sale while durable lifecycle and authorization are unimplemented.
14. Customer, Orders, Inventory, Credit, Cash, Administration, Employees, Dashboard and Reports integrations consume their single owner keys; no duplicate aliases or hidden bypass paths.
15. On a Flutter-equipped machine, execute focused tests and Android/Windows offline acceptance; source-only checks never count as successful runtime verification.

## E. Open Decisions / Conflicts / Needs Verification

| ID | Open decision / conflict | Explanation / required verification |
|---|---|---|
| NV-01 | Canonical feature catalog reconciliation | Module-level `sales` exists, while all `sales.<submodule>` and function-level keys listed here are a proposed visibility contract. Verify locally effective Hosting-sourced feature codes, permissions, aliases and actual per-key UI/service enforcement before activation. Flat legacy keys, if present, must be mapped deliberately rather than silently duplicated. |
| NV-02 | Missing direct Credit & Dues module document/folder | Credit is an approved separate business area and may be provisioned as a hosted feature group, but no direct `lib/features/credit/Functional Expectation.md` was present in the inspected 15-folder tree. `credit.*` owner keys used above are provisional until the authoritative Credit module document/catalog is verified; do not add a folder. |
| NV-03 | Transaction-level authorization | Current SalesService verifies activated device/current branch and enabled module, but separate Sale create/post/discount/void/payment role, plan and per-function checks are not established by existing source inspection. Deny by default after integrating authoritative local policies. |
| NV-04 | Credit initiation versus collection | Current credit checkout posts an unpaid invoice even for walk-in customers; explicit debtor identity, limits, due date, collection allocation and credit approval need Credit ownership and safeguards. Sales Payments remains an interim unpaid/collection display, not a full Credit ledger. |
| NV-05 | Noncash verification and pending semantics | UPI/card/bank are currently pending; verified confirmation, cancellation, references, refund/reversal and reconciliation require agreed Cash/processor contracts. Recent-unpaid display is based on confirmed-only amounts, whereas collection prevention counts pending plus confirmed: UI explanation must stay precise. |
| NV-06 | Current overview/history bound | SalesService.load currently reads the latest 500 current-branch DRAFT/POSTED entries; this may omit older bills even for today's figures, recent collection and due totals. Full-period queries, pagination and report drill-down are not implemented. |
| NV-07 | Quotation, proforma, sales order and recurring persistence | The two current tabs contain labels/notices rather than durable quoted orders or schedules. A separately approved document lifecycle, conversion source references, recurrence eligibility and idempotent scheduling design are needed; no database assumptions or SQL belong in this document. |
| NV-08 | Invoice tax/numbering/branding | Current basic PDF does not establish a legally compliant GST tax invoice, printer compatibility or approved branch numbering scheme. Admin/Branches settings ownership is documented, but Sales consumption and fiscal rules need decisions and tests. |
| NV-09 | Inventory movement abstraction | Current posting performs the sale-linked movement inside SalesService; Inventory's reusable `inventory.stock_ledger.record_sale_post` is proposed, not a currently verified standalone API. Refactor must preserve single local atomic commit and no duplicate events. |
| NV-10 | Orders-to-Sales end-to-end consistency | Orders documentation marks `orders.live_orders.send_to_billing` implemented, but full order close, held bill status handoff, user journey and double-conversion guard need device testing and agreed owner state coordination. |
| NV-11 | Historical bulk import provenance | CSV and XLSX file validation plus historical invoice import exist. Historical refund reconciliation, noncash historical proof, imported actor identity, multi-currency historical documents, tax identity and provenance need separate approval. |
| NV-12 | Customer historical identification and cross-branch identity | Customer selection is local to an eligible branch and may allow tenant-level master identities. Verify master visibility rules to prevent any branch's foreign operational data from following the customer reference. |
| NV-13 | Invoice text/image/share variants | Free WhatsApp PDF attachment exists with Android-only behavior and a clipboard fallback. Approved/prior designs for compact text invoices (Number Table and Box Table), image output and Windows direct WhatsApp have not been verified as implemented in Sales History. |
| NV-14 | Employee and cash-session attribution | Sales invoices do not yet show verified cashier attribution or commission policy integration; Cash Handling drawer sessions and Employee incentives must be linked without modifying prior posted facts. |
| NV-15 | Tax default canonical key alignment | The Administration-owned canonical key is `admin.business_settings.tax_defaults`, consistent with the existing `admin.*` namespace even though the module folder is `administration/`. Branches reuses the key for an authorized, current-branch read-only summary. Sales and Purchase reuse the defaults while retaining ownership of invoice-specific tax calculations; do not introduce a separate tax-policy alias. |
| NV-16 | Future Sales-to-retailer stock transfer | Cross-business supplier sale to retailer-owned KALLAH ID and automatic stock increment were discussed. A sender's sale is not receiving-branch permission to write stock; recipient acceptance and authenticated, addressed business handoff require separately approved integration. |
| NV-17 | Full conversation access and unverified documents | The available prior-conversation summaries and current eight related repository documents were reviewed. Full transcripts/direct links for every other 15-module discussion, including a dedicated Credit conversation and some Dashboard/Reports/Returns/Cash documents, were not independently retrievable. Missing detail remains Needs Verification rather than invented approval. |
| NV-18 | Build and runtime verification | Source-level GitHub reads verify present classes/methods, not a green Flutter build or successful Android/Windows billing flow. Run `flutter analyze`, `flutter test test/sales_billing_test.dart` and real platform payment/stock/PDF permission tests before calling these workflows production-ready. |

## F. Source References

### Inspected implementation on `v1.0.1`

- **Sales entry point and seven tabs:** [`lib/features/sales/sales_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_page.dart).
- **Sales calculations, branch checks, posting, payments and historical import:** [`lib/features/sales/sales_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_service.dart).
- **Cart, quantities, customer and tender controls:** [`lib/features/sales/sales_new_bill_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_new_bill_page.dart).
- **Overview:** [`lib/features/sales/sales_overview_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_overview_page.dart).
- **Quotation/proforma placeholder:** [`lib/features/sales/sales_quotation_orders_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_quotation_orders_page.dart).
- **Held bills/recurring placeholder:** [`lib/features/sales/sales_hold_recurring_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_hold_recurring_page.dart).
- **Bill History PDF/WhatsApp:** [`lib/features/sales/sales_history_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_history_page.dart).
- **Payments view:** [`lib/features/sales/sales_payments_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_payments_page.dart).
- **Bulk Sales import page:** [`lib/features/sales/sales_bulk_import_page.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/sales_bulk_import_page.dart).
- **Existing historical import parser and Import access checks:** [`lib/features/administration/data_import_service.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/data_import_service.dart).
- **Existing shared app navigation:** [`lib/app.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/app.dart).
- **Local UI preference source:** [`lib/core/common/app_data_provider.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/app_data_provider.dart).
- **Shared submodule navigation template:** [`lib/ui_kit/sub_module_navigation.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/ui_kit/sub_module_navigation.dart).
- **Single encrypted local database manager:** [`lib/core/database/app_database.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/app_database.dart).
- **Shared WhatsApp attachment helper:** [`lib/core/common/whatsapp_share.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/common/whatsapp_share.dart).
- **Sales source tests:** [`test/sales_billing_test.dart`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/test/sales_billing_test.dart).
- **Cross-project rules:** [`.ai/AGENT_RULES.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/AGENT_RULES.md).
- **Project decisions and handoff:** [`.ai/PROJECT_CONTEXT.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/PROJECT_CONTEXT.md).

### Verified related module expectation documents (same branch)

- [Administration — Functional Expectation.md](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/Functional%20Expectation.md).
- [Branches — Functional Expectation.md](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/branches/Functional%20Expectation.md).
- [Customers — Functional Expectation.md](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/customers/Functional%20Expectation.md).
- [Employees — Functional Expectation.md](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/employees/Functional%20Expectation.md).
- [Inventory — Functional Expectation.md](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/Functional%20Expectation.md).
- [Orders — Functional Expectation.md](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/Functional%20Expectation.md).
- [Purchase — Functional Expectation.md](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/purchase/Functional%20Expectation.md).
- [Suppliers — Functional Expectation.md](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/suppliers/Functional%20Expectation.md).

### Prior conversation and decision topics consulted

- Sales & Billing Module Development: the seven-tab approval, 22-feature planning inventory, 10-NEW/4-MODIFY file approval, and recorded implementation/commit discussion.
- Credit & Dues Module Development: explicit separate credit domain for customer receivables, supplier payables, collection and approval; direct full transcript and authoritative key list Needs Verification.
- Orders & Tables, Inventory & Stock, Customers, Suppliers, Purchase, Administration, Employees, Branches: the verified related expectation documents above and their stated owner-to-consumer contracts.
- Dashboard and Reports & Analytics planning: retain strictly single-branch POS and distinguish operational Sales counters from Dashboard KPIs and detailed Reports; original full conversations Needs Verification.
- WhatsApp invoice-sharing discussions: free/manual user-controlled PDF/image sharing, phone-sized Number Table and Box Table text layouts; exact discussion links Needs Verification.
- Returns & Refunds, Cash Handling, Expenses, Assets & Maintenance, dedicated Credit, and remaining module conversations: interfaces are recorded only at known ownership level; full conversation detail or dedicated expectation document not independently available at this snapshot.

### Explicit document-only boundary

This file records expected functional ownership and gaps. It does not implement code, add functionality, activate feature flags, change a local or hosting data model, specify any CREATE/ALTER SQL, deploy a backend, or authorize changes outside this existing Sales folder.

### Coverage counts

- **Existing Sales submodules covered:** 7.
- **Distinct function entries in seven submodule tables:** 36 (Overview: 6; New Billing: 10; Quotations & Orders: 3; Hold & Recurring: 2; Bill History: 5; Payments & Credit: 7; Bulk Import: 3).
- **Cross-module dependency matrix relationships:** 29.
- **Open decisions / conflicts / verification items:** 18.
- **Status key enforcement:** described as required behavior, not currently verified as universally operational.
