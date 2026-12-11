# KALLAH POS — Reports & Analytics Module Functional Expectation

> **Repository:** `mani-baskar/App_Kallah_POS`  
> **Branch:** `v1.0.1`  
> **File:** `lib/features/reports/Functional Expectation.md`  
> **Research baseline:** Direct read-only inspection of the target branch and 15 other module expectation documents on 21 November 2026.  
> **Document status:** Functional requirements and canonical feature ownership proposal only. It is not approval to implement Reports UI, services, schema, migrations, API, hosted reporting or configuration changes.

## A. Module Overview

**Module name:** Reports & Analytics. **Verified module identifier:** `reports`. **Existing folder:** `lib/features/reports/`. **Purpose:** explain **why and where** the authorized active branch makes revenue, incurs cost, loses margin, ties up stock and changes operating patterns, using detailed, traceable, read-only local analysis rather than duplicating Dashboard summaries or source-module transactions.

**Verified existing submodules: 0 (none).** On the inspected branch the Reports folder contains `.gitkeep` and no Reports-owned Dart screen/service. The existing `lib/core/database/Data Inject/Modules/Reports & Analytics.json` registers module ID `reports`, title, icon and seed status. The shared `lib/app.dart` renders enabled module navigation; neither seed metadata nor generic fallback is a Reports analytics implementation. **Proposed total: 7 submodules** shown below; none is currently an implemented Reports submodule.

| Order | Proposed submodule / UI label | Visibility key | Display items summary | Implementation status |
| --- | --- | --- | --- | --- |
| 1 | Overview | `reports.overview` | Report categories, report search, favourites, recent runs, saved definitions, current-branch label, freshness/coverage badges, gated entry links, empty and error states. | Proposed; no Reports UI yet |
| 2 | Sales & Profit Analysis | `reports.sales_profit` | Invoice profitability grid, product margin breakdown, discounts, returns adjustments, cost-coverage flags, period variance, transaction source links, leakage exceptions. | Proposed; no Reports UI yet |
| 3 | Inventory & Purchase Analysis | `reports.inventory_purchase` | Stock-ageing detail, slow/dead stock, turnover, valuation gaps, purchase-price variance, wastage loss, adjustment causes, supplier purchase patterns and replenishment effectiveness. | Proposed; no Reports UI yet |
| 4 | Financial & Tax Reports | `reports.financial_tax` | P&L statement, cost classifications, expense drill-down, cash movement bridge, settlement status, budget variance, due ageing, tax evidence, audit coverage and incomplete-data banners. | Proposed; no Reports UI yet |
| 5 | People & Business Analysis | `reports.customers` | Customer retention/cohorts, frequency, observed value, segment contribution, staff productivity, staffing-cost ratio, incentive effectiveness, supplier reliability and privacy-safe report views. | Proposed; no Reports UI yet |
| 6 | Orders, Trends & Forecast Analysis | `reports.orders` | Fulfilment time, order-mode breakdown, cancellation causes, table utilization, peak hours, seasonal patterns, forecast results, historical comparisons and source sufficiency. | Proposed; no Reports UI yet |
| 7 | Custom Report Studio | `reports.report_studio` | Dataset selector, column picker, filters, group-by, aggregations, pivot rows/columns, preview, saved definitions, run log, PDF/Excel/CSV, share, scheduling constraints and source audit. | Proposed; no Reports UI yet |

**Ownership separation:** Dashboard owns short current-branch KPI cards, privacy-masked visual summaries, simple charts, trend previews and alerts. Sales, Inventory, Purchase, Orders, Cash, Credit, Expenses, Returns, Employees, Customers, Suppliers, Assets and Branches own their own transactions and operational records. Reports owns **detailed analytical presentations, cross-source read-only interpretations, explicit calculation lineage, forecasts when supported, custom pivots, and report-format export**. It must call or consume the owner's canonical data and functions; it must not create a second billing engine, stock ledger, cash book, budget policy, credit ageing calculation, supplier quotation comparison or security audit editor.

**No cross-branch Reports:** An earlier planning draft mentioned branch profitability comparisons; that conflicts with the project's later explicit single-active-branch rule. No all-branches option, comparison to other branches, tenant aggregate, branch ranking, other-branch staff or financial data is allowed. The former Branch & Forecast heading is therefore replaced by **Orders, Trends & Forecast Analysis**, and all comparisons refer only to different time windows, products, categories or permissible actors **within the same active branch**.

### Architecture, feature keys and access contract

1. **Strict local-first:** All business report source reads, calculations, pivots, filters and exports use the device's authorized local encrypted SQLCipher SQLite state through existing `AppDatabase` and shared owner services. Hosting provides only backup, synchronization, and centrally managed configuration distribution. A remote connection never becomes a reporting prerequisite or alternate operational database.
2. **One branch:** Resolve tenant identity and active `branch_id` from the activated device's local authorization. Treat user-entered branch IDs, saved filters, exported source links, sync messages and deep links as untrusted. Foreign-branch records must neither be loaded nor indirectly inferred from totals, counts or comparison denominators. A relevant transfer may show only the receiving/sending current-branch side and minimum counterparty identity authorized by Branches policy.
3. **Module visibility:** The user's local SQLite “modules” configuration is implemented as `app_modules` in the current source. Module key `reports` uses effective `enabled = 0` (Hide) or `1` (eligible to show, not automatic permission). It gates all navigation and direct routes. Bundled JSON is not an activated permission grant.
4. **Submodule visibility:** User-facing “features” are backed by local `app_features` in current code. Proposed keys are `reports.overview`, `reports.sales_profit`, `reports.inventory_purchase`, `reports.financial_tax`, `reports.customers`, `reports.orders`, and `reports.report_studio`. Value 0 hides the complete submodule and *every* entry point; value 1 requires further checks. Actual published feature catalog remains **Needs Verification**.
5. **Function visibility:** Each function's single proposed canonical key is `<owner_module>.<owner_submodule>.<snake_case_function>`, all lowercase and dot-separated. A value 0 hides/disables all buttons, tabs, menus, options, charts, exports, schedules, saved entries and actions representing that function, including displays in consuming modules. It also causes direct service/deep-link invocation to fail closed. Value 1 never overrides local branch, actor, device, plan, role or sensitive-field authorization.
6. **One business function, one key:** If Reports consumes `credit.accounts.customer_due_ageing`, `cash.audit.daily_cash_book` or `inventory.overview.stock_valuation`, the **owner's** key remains the only key controlling that business calculation; Reports can separately gate its **new analytical presentation**, not mint an alternate credit ageing, cash-book or valuation function. For shared report navigation and existing external document references, retain the already referenced `reports.overview.branch_reports_navigation`, `reports.customers.customer_retention_analysis` and `reports.orders.fulfillment_analysis`.
7. **Sensitive finance and personal data:** Role, plan, device and privacy authorization govern on-screen aggregates, drill-down, saved reports, file exports and share actions. Reuse existing Dashboard OS-auth privacy guard policy rather than duplicating biometric storage/verification. A hidden value must not remain visible in a preview, tooltip, CSV cell or exported file after access is revoked.
8. **Explicit financial semantics:** Revenue, cash collected, UPI intent, due outstanding, operating cost, stock purchase, refund requested, refund approved and refund paid are different states. Draft/void entries do not become revenue; supplier PO does not become inventory or payable; stock purchases are not automatically operating expense. Only approved owner-sourced facts enter compatible report measures.
9. **Reuse existing code and UX first:** Existing `AppDataProvider`, `AppDatabase`, `UiSubModuleNavigation`, UI Kit, `pdf`, `excel`, `csv` and sharing support are reuse candidates, not proof report operations work. Overview stays first. Any future Reports-specific pages/services need a separate explicit file-by-file proposal and approval.
10. **No schema phase in this document:** No table design, CREATE/ALTER SQL, hosting database design, migration, endpoint or undocumented data contract is implied.

### Verified baseline and status interpretation

- **Implemented shared foundation (outside Reports):** Module metadata ID `reports`; activated module/feature SQLite readers in `AppDatabase`/`AppDataProvider`; existing shared UI Kit; Dashboard JSON-based visuals and privacy behavior; Sales/Inventory/Orders features and Administration import capabilities as separately documented. These are not Reports-owned business functions.
- **Implemented Reports-specific functionality:** **None verified**. All functional table rows below are `Proposed` or `Future`; the existing generic module presentation is not an implemented analytics screen.
- **Proposed:** Intended read-only report screens/calculations that require an approved implementation and any verified source contract.
- **Future:** Needs new source coverage, historical snapshots, owner-module lifecycle completion, a validated compliance/scheduler contract or further approval.
- **Needs Verification:** Current runtime flags, unavailable evidence, unresolved owner contracts or pending technical/business decisions are recorded in section E, not falsely marked `Implemented`.

## B. Submodule Functional Tables

The table keys represent a proposed canonical contract, not confirmed `app_features` entries. All rows inherit the active-branch, offline-first, privacy, direct-invocation and single-owner rules above.

### 1. Overview

**Purpose:** Provide a searchable, permission-filtered directory of detailed reports and routes to existing saved report definitions; do not duplicate Dashboard KPIs or charts.

**Display items:** Report categories, report search, favourites, recent runs, saved definitions, current-branch label, freshness/coverage badges, gated entry links, empty and error states.

**Submodule visibility key:** `reports.overview` (proposed). Effective value 0 hides the tab, swipe target, content, shortcuts and deep links. Value 1 is only a prerequisite; each function requires its own independent gate.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Reports workspace, searchable/filterable report catalog, favourites & permission filtering | Intention: Provide a permission-filtered directory of analytical reports for the active branch. Covers opening the Reports library, searching/filtering across Sales, Inventory, Finance, People, Orders, and Custom categories, toggling favourite reports, and hiding unauthorized report definitions. | `reports.overview.open` | Reports & Analytics / Overview | Reports; Administration; All Reports submodules | Local activation and effective module/feature policy -> branch-scoped report library; no cross-branch selector. | Proposed |
| Cross-module branch reports navigation & context-preserving filter handoff | Intention: Accept drill-down navigation from Dashboard, Branches, Sales, Orders, Expenses, Cash, Customers, Employees, Purchase, and Assets into active-branch detailed reports while preserving permitted date/category/status filter context and rejecting foreign branch IDs. | `reports.overview.branch_reports_navigation` | Reports & Analytics / Overview | Dashboard; Branches; Sales; Employees; Assets; Reports; Orders; Expenses; Cash; Customers | Source module report intent and local current branch -> gated Reports destination; no duplicate report calculation in consumer. | Proposed |
| Saved report launch, recent run history, source-coverage badges & empty/error states | Intention: Disclose dataset completeness before users rely on analytical outputs and provide quick access to saved/recent runs. Covers opening Report Studio saved definitions, listing recent report runs, badging incomplete/pending-sync/estimated sources, and showing clear empty/denied states. | `reports.overview.source_coverage_notice` | Reports & Analytics / Overview | Reports; Administration; Custom Report Studio; Dashboard | Current-branch local source availability and sync diagnostics -> explicit freshness/completeness labels. | Proposed |

### 2. Sales & Profit Analysis

**Purpose:** Explain how posted branch sales produce realized revenue and defensible line-level margins, rather than recreating billing, cashier collection or Dashboard sales charts.

**Display items:** Invoice profitability grid, product margin breakdown, discounts, returns adjustments, cost-coverage flags, period variance, transaction source links, leakage exceptions.

**Submodule visibility key:** `reports.sales_profit` (proposed). Effective value 0 hides the tab, swipe target, content, shortcuts and deep links. Value 1 is only a prerequisite; each function requires its own independent gate.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Invoice & product gross margin analysis, historical cost validation & gross profit bridge | Intention: Explain realized invoice- and item-level gross profitability using defensible historical cost snapshots. Covers decomposing posted bills to line margins, reconciling gross revenue to COGS, and explicitly flagging missing historical costs rather than backfilling current prices. | `reports.sales_profit.invoice_profit_detail` | Reports & Analytics / Sales & Profit Analysis | Sales History; Reports; Dashboard drill-down; Inventory; Sales; Financial & Tax Reports | Posted Sales snapshots + approved Returns + historical cost evidence -> permission-filtered invoice report. | Proposed |
| Discount impact, return-adjusted net revenue bridge, loss-making sales & price sensitivity | Intention: Identify margin leakage from discounts, returns, and negative-margin pricing. Covers attributing line/bill discounts, reconciling gross posted sales minus approved returns to net retained revenue, listing verified loss-making transactions, and analyzing historical price changes. | `reports.sales_profit.return_adjusted_revenue` | Reports & Analytics / Sales & Profit Analysis | Sales; Reports; Returns; Inventory | Sales posted invoices + Returns-approved corrections -> net recognized sale and source links. | Proposed |
| Period sales variance, payment-realization breakdown, category/item mix & invoice drill-down | Intention: Compare same-branch sales performance across periods, tender statuses, and product categories with source traceability. Covers period-over-period variance, confirmed cash vs pending UPI/credit breakdown, category/item contribution mix, and drill-down to original Sales/Returns/Credit records. | `reports.sales_profit.period_sales_variance` | Reports & Analytics / Sales & Profit Analysis | Dashboard drill-down; Reports; Sales; Cash; Credit; Inventory; Sales History; Returns | Branch-scoped qualified period totals -> absolute and percentage variance with denominators. | Proposed |

### 3. Inventory & Purchase Analysis

**Purpose:** Analyze cost tied up in current-branch inventory and procurement outcomes while leaving masters, counts, receipts and supplier documents to their owners.

**Display items:** Stock-ageing detail, slow/dead stock, turnover, valuation gaps, purchase-price variance, wastage loss, adjustment causes, supplier purchase patterns and replenishment effectiveness.

**Submodule visibility key:** `reports.inventory_purchase` (proposed). Effective value 0 hides the tab, swipe target, content, shortcuts and deep links. Value 1 is only a prerequisite; each function requires its own independent gate.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Stock ageing, fast/slow/dead-stock exposure, turnover ratio & shelf-life expiry analysis | Intention: Analyze capital tied up in active-branch inventory, movement velocity, and obsolescence risk. Covers receipt-age banding, fast/slow/dormant item velocity and value at risk, stock turnover ratios (when COGS/average stock are complete), and lot/expiry exposure. | `reports.inventory_purchase.stock_ageing` | Reports & Analytics / Inventory & Purchase Analysis | Inventory; Purchase; Reports; Sales; Expenses; Returns | Inventory accepted receipt/movement history -> current-branch age bands and value. | Proposed |
| Stock valuation bridge, count adjustment root causes, wastage loss & costing quality guard | Intention: Reconcile current stock valuation estimates with historical movements and explain shrinkage/wastage losses. Covers bridging current branch valuation to movement costs, grouping physical count adjustments by reason, tracing damage/spoilage/rejection losses, and disclosing missing costs or negative balances. | `reports.inventory_purchase.stock_valuation_bridge` | Reports & Analytics / Inventory & Purchase Analysis | Inventory; Financial & Tax Reports; Returns; Expenses; Reports; Purchase | Inventory-owned stock value and qualified movement inputs -> non-posting valuation bridge. | Proposed |
| Purchase price variance (PPV), supplier/category spend mix & replenishment lead-time effectiveness | Intention: Evaluate procurement cost trends, vendor spend concentration, and stockout recovery speed. Covers comparing actual invoiced unit costs against baseline/prior costs, summarizing purchase spend by supplier and category, and analyzing low-stock-to-receipt replenishment lead times. | `reports.inventory_purchase.purchase_price_variance` | Reports & Analytics / Inventory & Purchase Analysis | Purchase; Suppliers; Inventory; Reports | Purchase invoices/accepted receipts + unit normalization -> cost variance with source references. | Future |
| Supplier performance report | Intention: Produce authorized current-branch supplier period trends for delivery timeliness, fulfillment, accepted quality and purchase outcomes, with source-linked drill-down/export and no separate supplier transaction workflow Covers: Reuse verified Purchase receipt/order facts, Suppliers-owned relationship indicators and Returns quality outcomes -> branch-scoped period analysis; exclude missing or unverified evidence. | `reports.inventory_purchase.supplier_performance_report` | Reports & Analytics / Inventory & Purchase Analysis | Suppliers / Supplier Connect & Performance; Purchase; Reports | Reuse verified Purchase receipt/order facts, Suppliers-owned relationship indicators and Returns quality outcomes -> branch-scoped period analysis; exclude missing or unverified evidence. | Future |

### 4. Financial & Tax Reports

**Purpose:** Produce reconciled current-branch management statements and tax evidence without duplicating expense approvals, cash custody, supplier settlement, payroll or statutory filing.

**Display items:** P&L statement, cost classifications, expense drill-down, cash movement bridge, settlement status, budget variance, due ageing, tax evidence, audit coverage and incomplete-data banners.

**Submodule visibility key:** `reports.financial_tax` (proposed). Effective value 0 hides the tab, swipe target, content, shortcuts and deep links. Value 1 is only a prerequisite; each function requires its own independent gate.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Branch Profit & Loss (P&L) statement, OPEX vs capital scope, expense/budget variance & source trace | Intention: Produce a reconciled active-branch management P&L statement with strict cost classification and drill-down lineage. Covers combining qualified net sales, COGS, and recognized OPEX (excluding capital assets, stock purchases, drawings, and advances), deep budget-vs-actual variance, and tracing every line to its owner document. | `reports.financial_tax.branch_profit_loss` | Reports & Analytics / Financial & Tax Reports | Dashboard drill-down; Administration; Reports; Expenses; Purchase; Assets; Cash; Sales; Employees | Qualified Sales/Returns/Inventory/Purchase/Expenses sources -> read-only P&L; no journal posting. | Proposed |
| Cash-to-income bridge, drawer variance history, AR/AP ageing views & payment reconciliation | Intention: Reconcile accrual/invoice figures against physical cash custody, pending digital tenders, and open receivables/payables. Covers bridging Cash daily books to Sales/Expense recognition, analyzing drawer shortage/excess history, presenting Credit-owned AR/AP ageing, and listing pending/unreconciled payment discrepancies. | `reports.financial_tax.cash_movement_income_bridge` | Reports & Analytics / Financial & Tax Reports | Cash; Expenses; Sales; Reports; Administration; Credit; Customers; Suppliers; Purchase; Returns | Cash-owned book + supported Sales/Credit/Expense sources -> labeled bridge and unmatched items. | Proposed |
| Period tax summary, taxable invoice/credit-note register & statutory GST compliance export | Intention: Aggregate finalized taxable sales, purchases, and return adjustments for tax audit and statutory export. Covers period CGST/SGST/IGST summaries, invoice- and credit-note-level tax registers with completeness flags, and guarded GST compliance exports. | `reports.financial_tax.tax_summary` | Reports & Analytics / Financial & Tax Reports | Sales; Purchase; Returns; Administration; Reports | Sales/Purchase/Returns tax snapshots + locally effective tax policy -> tax evidence summary. | Future |

### 5. People & Business Analysis

**Purpose:** Analyze customer cohorts, staff effectiveness and supplier outcomes over time; preserve Customer, Employee and Supplier owners' operational management and privacy responsibilities.

**Display items:** Customer retention/cohorts, frequency, observed value, segment contribution, staff productivity, staffing-cost ratio, incentive effectiveness, supplier reliability and privacy-safe report views.

**Submodule visibility key:** `reports.customers` (proposed). Effective value 0 hides the tab, swipe target, content, shortcuts and deep links. Value 1 is only a prerequisite; each function requires its own independent gate.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Customer retention & cohort analysis, visit frequency, segment revenue & observed/predicted CLV | Intention: Analyze active-branch customer loyalty, repeat visit cohorts, segment revenue contribution, and customer value over time. Covers repeat/retention cohort progression, visit frequency distributions, Customer Group revenue contribution, inactivity recency analysis, and observed vs forecasted lifetime value. | `reports.customers.customer_retention_analysis` | Reports & Analytics / People & Business Analysis | Customers / Feedback & Insights; Reports; Customers; Sales | Qualified Customers identity + Sales posted purchases -> period cohort and retention outcomes. | Proposed |
| Employee sales productivity, staffing-cost-to-sales ratio, incentive efficiency & HR privacy masking | Intention: Evaluate workforce sales attribution and payroll/commission efficiency with strict role-based salary masking. Covers attributed posted sales per employee/shift, finalized payroll cost vs branch revenue ratios, commission cost vs return-adjusted net sales, and personal-data redaction. | `reports.customers.employee_sales_productivity` | Reports & Analytics / People & Business Analysis | Employees; Sales; Reports; Expenses; Returns; Customers; Suppliers; Administration | Sales salesperson references + Employees eligible roster -> productivity table. | Future |
| Supplier delivery timeliness reliability & defect/return quality impact report | Intention: Provide longitudinal supplier performance analytics from local Purchase receipts and Returns defect dispositions. Covers comparing supplier delivery commitments against accepted GRN timestamps/quantities and correlating rejected/returned defects with supplier purchases. | `reports.customers.supplier_delivery_reliability` | Reports & Analytics / People & Business Analysis | Suppliers; Purchase; Reports; Returns | Supplier commitments + Purchase receipt confirmations -> timeliness and completeness. | Future |

### 6. Orders, Trends & Forecast Analysis

**Purpose:** Explain branch-local order fulfilment, service patterns, demand and forecast quality without recreating the live Orders board or repeating Dashboard trend visuals.

**Display items:** Fulfilment time, order-mode breakdown, cancellation causes, table utilization, peak hours, seasonal patterns, forecast results, historical comparisons and source sufficiency.

**Submodule visibility key:** `reports.orders` (proposed). Effective value 0 hides the tab, swipe target, content, shortcuts and deep links. Value 1 is only a prerequisite; each function requires its own independent gate.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Order fulfilment & KOT delay analysis, mode mix history, cancellation causes & table utilization | Intention: Analyze restaurant and takeaway operational efficiency from recorded Orders & Tables lifecycle events. Covers end-to-end fulfilment durations, kitchen station delay root causes, historical dine-in/takeaway/parcel/delivery mix, cancellation reasons, and dining table turn/utilization rates. | `reports.orders.fulfillment_analysis` | Reports & Analytics / Orders, Trends & Forecast Analysis | Orders / Order History; Reports; Orders; Orders / Kitchen; Employees; Sales; Orders / Tables | Orders-owned status/time history -> order fulfilment distributions and exceptions. | Future |
| Peak-hour demand windows, day-of-week/seasonal trends & aligned historical period comparison | Intention: Identify intra-day rush hours, seasonal demand patterns, and period-over-period growth within the active branch. Covers hourly transaction heatmaps, day-of-week and festival/seasonal trend series, and aligned today/yesterday, month/month, and year/year comparisons. | `reports.orders.peak_hour_analysis` | Reports & Analytics / Orders, Trends & Forecast Analysis | Sales; Orders; Employees; Reports; Purchase; Dashboard drill-down | Time-normalized branch Sales/Orders history -> peak-hour ranking. | Proposed |
| Branch sales & item demand forecasting, forecast-vs-actual accuracy & data-sufficiency guard | Intention: Project upcoming branch revenue and product demand with explicit uncertainty bounds and data-sufficiency guards. Covers historical sales and item-demand projections, back-tested forecast-vs-actual error metrics, and suppressing synthetic forecasts when history is insufficient. | `reports.orders.sales_forecast` | Reports & Analytics / Orders, Trends & Forecast Analysis | Dashboard; Sales; Reports; Inventory; Purchase; Administration | Complete local historic sales series + validated forecast policy -> labeled projection. | Future |

### 7. Custom Report Studio

**Purpose:** Provide one reusable, access-controlled detailed report configuration, pivot, drill-down and export mechanism for all branches' own devices individually, never tenant-wide operations.

**Display items:** Dataset selector, column picker, filters, group-by, aggregations, pivot rows/columns, preview, saved definitions, run log, PDF/Excel/CSV, share, scheduling constraints and source audit.

**Submodule visibility key:** `reports.report_studio` (proposed). Effective value 0 hides the tab, swipe target, content, shortcuts and deep links. Value 1 is only a prerequisite; each function requires its own independent gate.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Custom Report Studio designer, authorized dataset/column selector & branch-scoped filters | Intention: Allow authorized users to configure custom read-only reports over permitted branch datasets. Covers selecting approved domain read models, picking role-permitted columns, and applying validated date, status, category, segment, and staff filters scoped to the active branch. | `reports.report_studio.open` | Reports & Analytics / Custom Report Studio | Reports; Administration; All business owner modules; Sales; Inventory; Orders | Permitted local report source catalogue -> configurable designer. | Proposed |
| Group/pivot builder, metric formula guard, bounded preview, source drill-down & lineage | Intention: Build mathematically valid grouped or pivoted views with transparent calculation formulas and source drill-down. Covers sum/count/average groupings, row/column pivots, rejecting invalid cross-unit/status combinations, bounded previews with pagination limits, calculation lineage footnotes, and drilling down to owner documents. | `reports.report_studio.pivot_table` | Reports & Analytics / Custom Report Studio | Reports; Sales; Cash; Inventory; Purchase; Returns; Administration; All Reports submodules | Validated group dimensions + metrics -> current-branch pivot output. | Proposed |
| Saved custom report definitions, reauthorized execution & local recurring schedule guard | Intention: Persist reusable custom report specifications and manage device-local scheduled runs honestly. Covers saving filter/column definitions, revalidating all permissions on every run, defining daily/weekly/monthly local schedules, and disclosing OS background execution limits. | `reports.report_studio.scheduled_reports` | Reports & Analytics / Custom Report Studio | Reports; Administration; Android; Windows | Saved report and approved recurrence -> future device-local scheduling eligibility. | Future |
| Guarded PDF, Excel (XLSX) & CSV report export, manual share & export run audit | Intention: Export and share authorized branch reports safely with privacy masking and formula-injection protection. Covers generating branch-scoped PDF, XLSX, and CSV report files, user-reviewed sharing, and logging report run/export audit metadata. | `reports.report_studio.export_pdf` | Reports & Analytics / Custom Report Studio | Reports; Administration; Administration / Access & Security | Authorized result -> existing PDF file capabilities -> reviewed local export. | Proposed |

## C. Cross-Module Dependency Matrix

The matrix is an ownership and expected-interaction contract. Reused keys are **not newly created Reports function keys**; they are references to the owning module's established documentation. `Proposed`/`Future` functionality in those documents remains unimplemented until verified.

| Canonical feature key | Primary function owner | Consumers / relevant Reports submodule | Expected interaction |
| --- | --- | --- | --- |
| `reports.overview.branch_reports_navigation` | Reports & Analytics / Overview | Dashboard; Branches; Sales; Employees; Assets | Gated navigation to a current-branch detailed report; no separate owner calculation. |
| `dashboard.overview.branch_sales_kpi` | Dashboard / Overview | Reports / Sales & Profit | Dashboard presents current-branch KPI; Reports independently explains underlying transactions without a duplicated KPI renderer. |
| `dashboard.overview.financial_privacy_guard` | Dashboard / Overview | Reports / Overview; Financial & Tax; People & Business | Reuse established sensitive-view protection policy; Reports enforces its own action and export authorization. |
| `sales.billing.post_bill` | Sales & Billing / New Billing | Sales & Profit; Financial & Tax; People & Business | Consume posted source facts; never post or edit bills from Reports. |
| `sales.history.preserve_invoice_snapshot` | Sales & Billing / Bill History | Sales & Profit; Financial & Tax | Use immutable invoice totals/pricing snapshots for historical audit and margin analysis. |
| `sales.overview.accurate_period_totals` | Sales & Billing / Overview | Sales & Profit; Orders, Trends & Forecast | Consume complete period facts when available; avoid capped recent list. |
| `inventory.overview.stock_valuation` | Inventory & Stock / Overview | Inventory & Purchase; Financial & Tax | Reuse current branch valuation; disclose estimate and historical costing limitations. |
| `inventory.stock_balance.on_hand_quantity` | Inventory & Stock / Stock Balance | Inventory & Purchase | Read owner stock balance without independent mutation or alternate ledger. |
| `inventory.stock_ledger.recent_movements` | Inventory & Stock / Stock Ledger | Inventory & Purchase | Use ledger source references for adjustment history and turnover only when complete history is available. |
| `purchase.overview.invoice_exception_count` | Purchase / Overview | Inventory & Purchase; Financial & Tax | Owner-provided exception status, not a fabricated payable or stock event. |
| `purchase.overview.expected_receipts` | Purchase / Overview | Inventory & Purchase; Orders, Trends & Forecast | Supplier and purchase expectations are not actual received inventory. |
| `suppliers.overview.performance_snapshot` | Suppliers / Overview | People & Business | Use Supplier-owned performance evidence; Reports owns deeper trend analysis. |
| `cash.audit.daily_cash_book` | Cash Handling / Reports & Audit | Financial & Tax | Physical drawer movement evidence, not equal to total revenue. |
| `cash.overview.variance_summary` | Cash Handling / Overview | Financial & Tax | Use accepted count-vs-expected variance, not automatically expense recognition. |
| `expenses.expense_entry.recognize_cost` | Expenses / Expense Entry | Financial & Tax | Read recognized source-linked operating cost once; no expense creation in Reports. |
| `expenses.budget_reports.actual_vs_budget` | Expenses / Budget & Reports | Financial & Tax | Use Expenses-owned budget eligibility and matched actuals; Reports provides deeper drill-down only. |
| `expenses.budget_reports.operating_scope` | Expenses / Budget & Reports | Financial & Tax; Inventory & Purchase | Respect OPEX exclusions for inventory, capital, drawings, advances and internal transfers. |
| `credit.accounts.customer_due_ageing` | Credit & Dues / Customer Credits | Financial & Tax; People & Business | Display canonical receivables ageing only; do not recalculate due schedule. |
| `credit.supplier_dues.supplier_due_ageing` | Credit & Dues / Supplier Dues | Financial & Tax | Use one Credit-owned supplier ageing rule; no duplicate settlement ledger. |
| `customers.overview.repeat_customer_rate` | Customers / Overview | People & Business | Use Customer-defined repeat eligibility, then produce deeper cohort analysis. |
| `customers.feedback_insights.customer_retention_summary` | Customers / Feedback & Insights | People & Business | Light Customer module summary feeds detailed Reports-owned cohort analysis. |
| `employees.salary_payroll.payroll_payment_status` | Employees / Salary & Payroll | People & Business; Financial & Tax | Only finalized eligible payroll and confirmed payment status may affect protected analysis. |
| `orders.history.order_list` | Orders & Tables / Order History | Orders, Trends & Forecast | Orders-origin history (not all Sales invoices) supplies accepted order records. |
| `orders.history.reports_handoff` | Orders & Tables / Order History | Orders, Trends & Forecast | Pass locally permitted report intent; Reports executes its own gated analysis. |
| `returns.sales_returns.calculate_return_value` | Returns & Refunds / Sales Returns | Sales & Profit; Financial & Tax | Use original invoice discount/tax rules and accepted correction outcome. |
| `returns.overview.approved_return_value` | Returns & Refunds / Overview | Sales & Profit; Financial & Tax | Approved return amount is not necessarily paid refund; show state accurately. |
| `assets.maintenance.downtime_tracking` | Assets & Maintenance / Maintenance | People & Business; Orders, Trends & Forecast | Use verified equipment downtime as context, without altering maintenance records. |
| `branches.stock_transfer.receipt_discrepancy` | Branches / Stock Transfer | Inventory & Purchase | Only active-branch transfer-side evidence may appear; counterparty business records remain inaccessible. |
| `admin.access_security.audit_log_view` | Administration / Access & Security | Custom Report Studio | Admin owns security/audit viewer; Reports may present safe analysis lineage without its own privileged audit console. |
| `admin.data_management.export_business_data` | Administration / Data Management | Custom Report Studio | Admin owns generic data extract; Reports owns report-format filters/exports. Do not share unrestricted extractor. |
| `admin.business_settings.financial_period` | Administration / Business Settings | Financial & Tax; Sales & Profit | Consume effective fiscal-period definition; never change settings from Reports. |
| `reports.customers.customer_retention_analysis` | Reports & Analytics / People & Business Analysis | Customers / Feedback & Insights | Preserve pre-referenced Reports canonical key for advanced cohort report. |
| `reports.orders.fulfillment_analysis` | Reports & Analytics / Orders, Trends & Forecast Analysis | Orders / Order History | Preserve pre-referenced Reports canonical key for fulfilment metrics. |

### Future Integration boundaries

- **Purchase, Supplier and Inventory:** Procurement, stock receipt and valuation evidence must become complete and source-traceable before advanced purchase variance or inventory turnover is shown as verified.
- **Credit & Dues:** Complete receivables/payables and ageing always use Credit's canonical owner calculation, not Sales' recent unpaid preview.
- **Returns & Refunds:** Reports may display approved corrections and payment status but cannot issue a credit note, restock an item or execute a payout.
- **Orders & Tables:** Kitchen timing, table utilization and fulfilment forecasts require actual recorded service events; order history must not include normal Sales-only bills by default.
- **Employees and Assets:** Protected finalized payroll, incentive, attendance and maintenance costs require their owners' accepted events and privacy policy.
- **Taxes and scheduling:** Filing-ready GST output, automatic recurring exports and external delivery require a separate validated product and platform contract.
- **External booking or supplier platform:** Future integrations can provide approved **current-branch** source evidence only; no cross-branch data is imported into the POS report store.

## D. Functional, Privacy and Architecture Acceptance Criteria

1. **Active branch isolation:** With two branches in the same tenant, every Reports query, cached result, search, drill-down, export, saved definition and future schedule resolves only the device's activated and authorized local `branch_id`; changing a filter, report ID or direct route cannot reveal a different branch. No cross-branch comparison, rankings, consolidated totals or all-branches filter exists.
2. **No operational edits:** Attempted bill creation, credit settlement, cash count, payroll posting, purchase approval, stock adjustment or customer update from Reports cannot perform writes. Owner module links require separate authorization.
3. **Offline correctness:** A valid current-branch report based on available local SQLCipher SQLite completes without hosting connectivity. Hosting remains for backup, approved sync and centrally managed configuration distribution, not the report computation source.
4. **No fabricated completeness:** Missing historical cost, return allocation, tax, payables, stock-age evidence or status confirmation produces an explicit unavailable/incomplete/estimated result, never a silent zero or false validated margin.
5. **Module-disabled test:** Effective local `reports = 0` removes every Reports menu/shortcut/route; direct invocation denies access.
6. **Submodule-disabled test:** Effective `reports.<submodule> = 0` removes its tab, swipe destination, search result, saved shortcut and share entry even if an earlier session cached navigation state.
7. **Function-disabled test:** Effective `reports.<submodule>.<function> = 0` hides or disables every related UI action, export choice, pivot operation, chart, scheduled action, shortcut and direct entry in all modules.
8. **Authorization beyond flag:** With a function enabled, an unauthorized role, unlinked device, invalid session, expired/restricted plan or wrong branch still receives a safe role/permission or plan-upgrade explanation without protected data leakage.
9. **Sensitive views:** Compensation, margin, customer identifiers, supplier commercial rates and protected finance fields respect current role and sensitivity policy; background/idle relocking follows the approved shared privacy guard, with no credentials or raw biometric storage.
10. **One canonical key:** Reusing a report in Dashboard/Customers/Orders/Branches does not create a duplicate consumer-side key or a second business processing implementation.
11. **Report status consistency:** Draft, cancelled, returned, pending UPI, collected cash, supplier obligation and accepted refund states remain distinguishable; no approved-but-unpaid event is presented as settled money.
12. **Financial source reconciliation:** Each figure supplies period, rounding/definition, source module and supported drill-down references; recognized payroll, asset and operating expenses are not counted twice.
13. **Profit accuracy:** Verified profit is available only when valid historical cost and accepted adjustment data exist; current unit cost alone cannot substantiate historical profit.
14. **Equivalent period comparison:** All compared date windows use identical local business-day boundaries, eligibility and denominators; a missing prior denominator displays not applicable instead of a misleading percentage.
15. **Order lifecycle:** Orders-origin only records drive fulfilment and kitchen/tables analysis; an ordinary Sales invoice is not automatically a restaurant order. Missing lifecycle timestamps are flagged.
16. **Data-quality warnings:** Gaps, limited snapshot windows, unsynced data, price or unit ambiguity, absent expiry records and unsupported tax fields show explanatory warnings and do not fabricate exact metrics.
17. **Export controls:** PDF/XLSX/CSV generate only authorized current-branch rows, mask protected fields, escape CSV/spreadsheet formula content, and show source coverage/period context. Generic Administrative extraction remains separately owned.
18. **Saved configuration reauthorization:** Opening, running, exporting or scheduling a saved report reevaluates all current local module, submodule, function, role, plan and branch gates; stored filters cannot authorize access by themselves.
19. **Forecast integrity:** Forecasts show an explicit model basis and insufficient-data cases, never promise sales; forecast accuracy compares a previously saved prediction with subsequent actuals, not a retrospectively fitted value.
20. **Background-schedule honesty:** A future locally scheduled report declares platform limitations and never claims successful execution or delivery when the app or operating system did not run it.
21. **UI reuse:** Overview is first and fixed; remaining tab presentation reuses existing `UiSubModuleNavigation` and theme/UI Kit after an approved implementation plan. No new folder structure follows from this document.
22. **Scope verification:** The only approved repository mutation for this task is this Markdown file; no code, database, schema, API, feature configuration, other documents or folder changes are authorized.

## E. Open Decisions / Conflicts / Needs Verification

| ID | Open decision or conflict | Required interpretation / resolution |
| --- | --- | --- |
| NV-01 | No Reports-specific Dart page/service, navigation or seven submodule tabs exist; the feature folder only contains `.gitkeep`. Module metadata entry exists but is not feature implementation. | Needs Verification before implementation: page design, reuse route and page file approval. |
| NV-02 | `reports` is a verified bundled module ID; effective locally synchronized `app_modules` entitlement on a particular activated device is not inspected. | Needs Verification: runtime entitlement, actor-specific local system state. |
| NV-03 | The proposed `reports.*` submodule/function keys are referenced in documents but exact authoritative `app_features` catalog and enforcement are unverified. | Needs Verification: canonical catalog publication and deny-on-direct-invocation hooks. |
| NV-04 | Earlier discussion proposed cross-branch profitability and branch comparisons, conflicting with later explicit single-branch POS rule. | Resolved: no other branch's operational data, branch selector, ranking or comparison; replace that scope with same-branch trends and Orders analysis. |
| NV-05 | Customer and Orders documents already reference `reports.customers.customer_retention_analysis` and `reports.orders.fulfillment_analysis`; the earlier draft headings used broader labels. | Resolved in this document provisionally: retain `reports.customers` and `reports.orders` as compatibility submodule namespaces with broader display titles; final synced naming Needs Verification. |
| NV-06 | Historical line cost, cost allocation, manufacturing yield and recognized inventory cost basis are not verified as complete. | Needs Verification before verified gross profit or accurate P&L; otherwise show Estimated/Incomplete/Unavailable. |
| NV-07 | Tax jurisdiction, GST slab/credit-note rules, taxable source coverage and statutory export format are not approved as a complete compliance contract. | Needs Verification; tax filing-ready export remains Future. |
| NV-08 | Credit & Dues canonical keys and local authority for receivables, payable ageing, settlement, allocations and pending UPI confirmation require integration validation. | Needs Verification; use the Credit document's owner keys, do not create new balances. |
| NV-09 | Customer retention denominator, cohorts and identity matching across imported historical invoices need a documented policy. | Needs Verification; do not imply predictive CLV with incomplete history. |
| NV-10 | Source timestamps for KOT preparation, table occupancy, cancellations, supplier receipt accuracy and lot expiry are not confirmed across all owner modules. | Needs Verification; related order/supplier/expiry analytics remain Future. |
| NV-11 | Report privacy beyond Dashboard, PDF/Excel/CSV format policy, storage retention, share recipients and report-group suppression are not approved. | Needs Verification; export/share must fail closed until approved. |
| NV-12 | Android and Windows background scheduling while app is closed, offline run completion, recurring delivery and retry policy are not verified. | Needs Verification; scheduled runs remain Future with device-local/manual fallback. |
| NV-13 | One older Administration document mentions `administration.*` in cross-module references while its proposed keys use `admin.*`; naming harmonization is not finalized. | Needs Verification; Reports reuse verified documentation owner keys and do not invent administration alias. |
| NV-14 | The user-shared ChatGPT Dashboard conversation URL and full transcripts of all other module discussions cannot be independently authenticated from the repository. | Needs Verification; decisions are cross-checked against current related `Functional Expectation.md` documents and local conversation context. |
| NV-15 | A few older module documents describe repository state before subsequent documentation commits; source baseline varies by document. | Needs Verification for subsequent implementation; the live `v1.0.1` tree was read again on 21 Nov 2026. |
| NV-16 | Cross-owner complete-period query contracts, historical return adjustments and reportable tax/cost statuses have not been end-to-end runtime tested. | Needs Verification; source presence is not evidence of supported accurate analytic computation. |

**Implementation approval:** This document describes expectations and explicitly does not authorize code, UI, feature-catalog, database, API or scheduler implementation. The present request approves creation of **this file only** in the already existing Reports folder.

## F. Source References

### Directly inspected repository source on `v1.0.1`

- [Project AI rules](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/AGENT_RULES.md) and [project context](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/.ai/PROJECT_CONTEXT.md).
- [Reports module seed metadata](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/core/database/Data%20Inject/Modules/Reports%20%26%20Analytics.json) (`id: reports`); [Reports feature folder](https://github.com/mani-baskar/App_Kallah_POS/tree/v1.0.1/lib/features/reports) (before this documentation commit, only `.gitkeep`).
- `lib/app.dart`, `lib/core/common/app_data_provider.dart`, `lib/core/database/app_database.dart`, `lib/core/system_sync/system_sync.dart`, `lib/core/common/sub_module_template_view.dart` and `lib/ui_kit/sub_module_navigation.dart`: shared module navigation, local configuration and reusable UI.
- `lib/features/dashboard/dashboard_page.dart` and `lib/core/database/Data Inject/Modules/Dashboard.json`: existing Dashboard data/UI, not Reports computation.
- `lib/features/sales/sales_page.dart`, `lib/features/sales/sales_service.dart`, `lib/features/inventory/inventory_service.dart`, `lib/features/orders/orders_service.dart`: existing owner code paths; Reports has no corresponding service.

### Related module expectation documents inspected read-only

- [`lib/features/administration/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/administration/Functional%20Expectation.md) — authorized import/export, security and financial setting ownership.
- [`lib/features/assets/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/assets/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.
- [`lib/features/branches/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/branches/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.
- [`lib/features/cash/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/cash/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.
- [`lib/features/credit_dues/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/credit_dues/Functional%20Expectation.md) — canonical outstanding, ageing and collections ownership.
- [`lib/features/customers/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/customers/Functional%20Expectation.md) — Customer retention summary and pre-referenced Reports retention key.
- [`lib/features/dashboard/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/dashboard/Functional%20Expectation.md) — single-scroll Dashboard, active-branch privacy and KPI ownership.
- [`lib/features/employees/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/employees/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.
- [`lib/features/expenses/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/expenses/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.
- [`lib/features/inventory/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/inventory/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.
- [`lib/features/orders/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/orders/Functional%20Expectation.md) — Orders history and the pre-referenced Reports fulfilment key.
- [`lib/features/purchase/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/purchase/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.
- [`lib/features/returns/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/returns/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.
- [`lib/features/sales/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/sales/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.
- [`lib/features/suppliers/Functional Expectation.md`](https://github.com/mani-baskar/App_Kallah_POS/blob/v1.0.1/lib/features/suppliers/Functional%20Expectation.md) — relevant owner-function responsibilities and future Reports dependencies.

### Conversation and design decisions considered

- Current **Reports and Analytics Module Development** conversation: separate detailed analysis from Dashboard; proposed seven areas; pivot, drill-down, variance, profit leakage, forecasting, exports and scheduling; operational edits stay with owner modules.
- **Dashboard Module Overview** and **Dashboard Functional Expectation** discussions (21 Nov 2026): remove all cross-branch analysis; Dashboard owns branch-level KPI and short visual summaries, not detailed report production.
- **Credit & Dues**, **Sales & Billing**, **Inventory & Stock**, **Orders & Tables**, **Cash Handling**, **Expenses**, **Returns & Refunds**, **Assets & Maintenance**, **Customers**, **Employees**, **Suppliers**, **Purchase**, **Branches** and **Administration** module conversations as reflected in the current same-branch expectation documents above.
- [User-shared Dashboard conversation link](https://chatgpt.com/s/t_6b012f4c23dc819195acb280e40001d0) — supplied as a reference; independent access to its full transcript is **Needs Verification**, so no inaccessible decisions are invented.

## G. Documentation Coverage and Strict Change Boundary

- **Reports module ID:** `reports`; **existing implemented Reports submodules:** 0; **proposed submodules:** 7.
- **Documented Reports-owned function entries:** 23 unique canonical keys; `Implemented`: 0, `Proposed`: 15, `Future`: 8. No runtime activation of proposed keys is claimed.
- **Cross-module matrix entries:** 33; **documented open/verification items:** 16; **related module expectation documents read:** 15.
- **Change boundary:** Only `lib/features/reports/Functional Expectation.md` may be added or updated and committed to `v1.0.1`. No other file/folder, code, database, API, metadata, tests, or configuration may change.
