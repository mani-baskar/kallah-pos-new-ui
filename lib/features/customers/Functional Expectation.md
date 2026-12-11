# KALLAH POS — Customers Module Functional Expectation

> **Repository:** `mani-baskar/App_Kallah_POS`  
> **Branch:** `v1.0.1`  
> **Output:** `lib/features/customers/Functional Expectation.md`  
> **Review date:** 2026-11-21  
> **Code baseline inspected:** `f3b341cf914cb3b479504f73a8455b9f4338ffff`  
> **Scope:** Functional contract only. No Dart source, configuration, SQL/hosting schema, API, migrations, file structure or runtime behavior is authorized by this document.

## A. Module Overview

**Module:** Customers (Customer Management). **Existing module ID:** `customers`. **Existing folder:** `lib/features/customers/`. **Purpose:** Maintain a trustworthy, privacy-aware relationship with customers served by the device's **one activated and authorized POS branch**, and provide reusable customer identity, group, loyalty, consent and feedback functions to Sales, Orders and other owner modules. Customers does **not** own invoice creation, payment posting, credit collection, refund settlement, multi-branch reporting or global customer data.

**Total proposed submodules: 7. Existing implemented Customers submodules: 0.** At the inspected baseline, this existing folder contains only `.gitkeep`. The seven entries below are functional proposals from the Customer Module conversation; they are not implemented Customer pages. Credit & Dues remains a linked customer presentation submodule while the business ledger and collection workflows belong to the separately proposed Credit module.

| # | Submodule | Proposed visibility key | Customer screen state |
| 01 | Overview | `customers.overview` | Not implemented in Customers |
| 02 | Customer Directory | `customers.customer_directory` | Not implemented in Customers |
| 03 | Customer Groups | `customers.customer_groups` | Not implemented in Customers |
| 04 | Loyalty & Rewards | `customers.loyalty_rewards` | Not implemented in Customers |
| 05 | Credit & Dues | `customers.credit_dues` | Not implemented in Customers |
| 06 | Communication & Engagement | `customers.communication_engagement` | Not implemented in Customers |
| 07 | Feedback & Insights | `customers.feedback_insights` | Not implemented in Customers |

### Verified implementation baseline and status interpretation

- **Implemented shared foundations, not Customer submodules:** bundled `Customers.json` identifies the `customers` module; `AppDataProvider` loads activated module and feature snapshots from SQLite; `SystemSync` distributes locally applicable module/feature/plan/roster configuration; `UiSubModuleNavigation` has pinned Overview, swipe/active-tab scrolling and five-second idle hide. None of these by itself implements a Customer page.
- **Implemented Customer-related consumers:** `SalesService.customers()` provides a locally queried customer picker for Sales, and Administration's `DataImportService` has Customers XLSX/CSV validation, duplicate matching and confirmed local import. A verified service does not imply a working Customer Directory button or the proposed feature key is already enforced.
- **Implemented:** The explicitly described operation was found in inspected code. It may be owned by another module. Its listed canonical function key can still be a **proposed identifier** awaiting catalog activation; code existence is not proof that the key is installed.
- **Proposed:** Defined functional expectation; Customer UI/permissions and most business flows are not yet implemented or approved for code delivery.
- **Future:** Deferred integration needing separate module owner, permissions, product rules, data design or service approval. **Needs Verification** is tracked under Open Decisions.

### Architecture, visibility, privacy and UI requirements

1. **Offline-first:** Every Customer-owned business decision, read and write operates against the activated, encrypted local SQLCipher SQLite through the existing `AppDatabase` patterns. Network calls cannot be required for a valid local customer operation. Approved backups, business synchronization and centrally managed configuration distribution are separate concerns, not remote business processing.
2. **Strict branch isolation:** Resolve the authorized active `branch_id` and tenant identity from activation/local SQLite for every list, profile, receipt link, reward, message, feedback and analytic. Never accept a foreign branch ID from a filter, QR link, imported worksheet or navigation route. No other branch's activity, staff, financials, dues, customer notes or customer operations may be displayed, imported or synchronized into the POS.
3. **Customer identity across branches:** A previously discussed tenant-level common profile conflicts with the later, stricter single-branch POS rule. A profile may use only identity records explicitly authorized for the active branch, with no cross-branch behavior or history. Tenant-wide deduplication and common profiles are **Needs Verification** or a future separately authorized application.
4. **Module visibility:** `customers` is the verified legacy module key. Effective activated local SQLite `app_modules` (user-facing “modules”) controls display (`enabled=0`: Hide; `enabled=1`: eligible to show). Bundled `Customers.json` is seed/preview metadata, not final runtime authority. The later unfiltered Hosting feature-group design keeps disabled modules in local SQLite but hidden from the normal menu.
5. **Submodule visibility:** Each proposed `customers.<submodule>` is resolved through the local `app_features` (“features”) catalog and local role/plan/device access. Value `0` hides the tab and every entry point; `1` is necessary but insufficient. Actual catalog existence/namespace must be verified.
6. **Function visibility:** Every function uses its owner-defined `<owner_module>.<owner_submodule>.<function>` key, lowercase snake_case, dot-separated. Value `0` hides or disables **all** copies of its button, menu, shortcut, option, action, chart or linked entry point. A `1` does not bypass role/plan permissions. A disabled Credit key never becomes available merely because `customers.credit_dues` is visible.
7. **Direct invocation protection:** Every command and sensitive read must revalidate the effective local module/submodule/function, active branch, authenticated actor, linked device, role and plan. On denial, fail closed and show the appropriate access restriction or plan-upgrade guidance, without revealing suppressed customer data.
8. **Single canonical owner:** Shared business actions are not duplicated in Customers. Sales owns invoices/bill adjustments and invoice text. Orders owns order execution. Cash owns payment posting. Credit owns receivables, collections and due follow-ups. Returns owns return/refund lifecycle. Administration owns the existing Excel/CSV engine and access policy. Reports owns deep analytical reporting. Customers owns relationship identities, groups, loyalty, consent and feedback.
9. **Permission and data minimization:** Employee, Senior Employee, Manager and Owner are the four established role types. The exact Customer action matrix is not approved. Mask private fields by role; collect DOB, special dates, GST details and notes only for approved purposes. Never expose personal notes in an invoice, WhatsApp text or public receipt.
10. **Shared UI:** When Customer pages are separately approved, reuse `UiSubModuleNavigation` and the app theme instead of inventing another tab framework. Overview is pinned first and cannot be reordered. The active swiped tab should scroll into view, labels must remain readable, the tab strip auto-hides after five seconds of idle time, user scrolling reveals it, and interaction follows the shared hide/show behavior. Customer-specific tab-order persistence and visual template style have **not** been implemented or selected.
11. **Owner handoffs and sync safety:** Local writes are durable first and carried by the already existing business sync mechanism when available. Linked transaction references must remain idempotent: no repeated loyalty award, collection, refund or import from a retry. Customer screens never write another module's monetary balances directly.
12. **External communications:** A manual share opens the user's device composer/share intent; it does not prove a message was sent or delivered. Promotional engagement always respects explicit customer consent and opt-out. Automated messaging and cloud/customer self-service are separate Future Integrations.

## B. Submodule Functional Tables

### 1. Overview

**Purpose:** A current-branch customer relationship snapshot and safe navigation, not a second business-wide Dashboard or Reports engine.  
**Display items:** Customer total, new/regular/inactive summaries, repeat-visit indicator, upcoming birthdays, attention queue, recent permitted activity, guarded shortcuts.  
**Visibility key:** `customers.overview` (**Proposed**; 0 hides tab, all entry points and actions; 1 still requires local owner-function authorization).  
**Customer page implementation:** Not implemented in the inspected `customers/` folder. Cross-owned Implemented rows describe verified shared services only.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Customers overview workspace, recent activity, attention queue & quick actions | Intention: Present the active-branch customer relationship landing view and permission-filtered shortcuts. Covers opening Overview, showing recent registrations/visits, queuing unresolved feedback or inactive-customer follow-ups, and providing quick search and submodule navigation. | `customers.overview.overview_landing` | Customers / Overview | Customers; Sales & Billing; Feedback & Insights; Credit & Dues; Administration | Local current-branch customer projections to read-only screen. | Proposed |
| Branch customer summary: total, regular, inactive & upcoming birthday counts | Intention: Summarize the active branch's customer base composition and upcoming consented birthday reminders. Covers counting total branch customers, repeat regular visitors, inactive customers over the configured interval, and upcoming birthdays. | `customers.overview.customer_count` | Customers / Overview | Customers; Dashboard; Reports & Analytics; Communication & Engagement | Current-branch customer records to aggregate count. | Proposed |
| New customer count | Intention: Show customers first registered in the selected local period without implying sales activity Covers: Authorized branch customer registration dates to count. | `customers.overview.new_customer_count` | Customers / Overview | Customers | Authorized branch customer registration dates to count. | Proposed |
| Repeat customer rate | Intention: Display customer repeat percentage with a documented denominator and no global comparison Covers: Local qualified customer visits to distinct-customer calculation; advanced period analysis stays in Reports. | `customers.overview.repeat_customer_rate` | Customers / Overview | Customers; Reports & Analytics | Local qualified customer visits to distinct-customer calculation; advanced period analysis stays in Reports. | Proposed |

### 2. Customer Directory

**Purpose:** Own customer master identity and current-branch relationship profile; serve other modules without owning their transactions.  
**Display items:** Searchable customer list, profile details, phone, name, date of birth, language, tax fields, addresses, consent, tags, active status, local histories and import link.  
**Visibility key:** `customers.customer_directory` (**Proposed**; 0 hides tab, all entry points and actions; 1 still requires local owner-function authorization).  
**Customer page implementation:** Not implemented in the inspected `customers/` folder. Cross-owned Implemented rows describe verified shared services only.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Customer directory list, profile view, group badges & consent status | Intention: Browse active-branch customer profiles and view relationship status badges. Covers paginated directory listing with role-masked columns, detailed customer profile view, Customer Group/tier badges, and communication opt-in/opt-out status indicators. | `customers.customer_directory.customer_profile_view` | Customers / Customer Directory | Customers; Sales & Billing; Orders & Tables; Customer Groups; Communication & Engagement | Directory selection to branch-scoped master details and permitted linked summaries. | Proposed |
| Customer name & normalized phone search / instant lookup | Intention: Provide fast, branch-scoped customer identity lookup for Customers, Sales, and Orders. Covers searching by name, normalized phone, or customer code and resolving entered phone numbers with disambiguation without cross-branch leakage. | `customers.customer_directory.name_and_phone_search` | Customers / Customer Directory | Customers; Sales & Billing; Orders & Tables | Entered query to branch-local index-backed identity lookup. | Proposed |
| Create, edit & deactivate customer profile with phone & duplicate validation | Intention: Manage the lifecycle of active-branch customer master records safely offline. Covers creating and editing customer profiles, validating country code/phone format, warning on same-branch duplicate candidates before save, and soft-deactivating/reactivating profiles without deleting transaction history. | `customers.customer_directory.add_customer` | Customers / Customer Directory | Customers; Sales & Billing; Orders & Tables; Administration; Administration / Data Management | Validated draft to local SQLite transaction to sync capture. | Proposed |
| Customer special dates, preferred language, service preferences & restricted staff notes | Intention: Maintain optional relationship personalization and staff-only notes on the customer profile. Covers consented DOB/anniversary dates, preferred communication language, product/service preferences, and role-restricted internal notes (never printed on receipts or shared messages). | `customers.customer_directory.customer_preferences` | Customers / Customer Directory | Customers; Communication & Engagement; Orders & Tables; Feedback & Insights; Administration / Access & Security | Customer-owned preferences to read-only reference in consumers. | Proposed |
| Addresses and preferred address | Intention: Maintain permitted local billing/contact/delivery addresses and an explicit default without creating an order Covers: Authorized address edits to customer profile; sales/orders copy a selected snapshot when needed. | `customers.customer_directory.addresses_and_preferred_address` | Customers / Customer Directory | Customers; Orders & Tables; Sales & Billing | Authorized address edits to customer profile; sales/orders copy a selected snapshot when needed. | Proposed |
| Tax identity | Intention: Maintain optional customer GST/tax identifier and only share necessary fields with Sales-owned invoices Covers: Validated customer tax identity to billing customer selection. | `customers.customer_directory.tax_identity` | Customers / Customer Directory | Customers; Sales & Billing | Validated customer tax identity to billing customer selection. | Proposed |
| Purchase history link | Intention: Open Sales-owned posted invoice history filtered to selected current-branch customer. Covers: no duplicate invoice engine (Selected customer and active branch to Sales-owned read-only invoice list). | `sales.history.customer_purchase_history` | Sales & Billing / History | Customers / Customer Directory | Selected customer and active branch to Sales-owned read-only invoice list. | Future |
| Order history link | Intention: Open Orders-owned history and preferences for the selected customer in this branch Covers: Selected customer to Orders-owned current-branch order summary. | `orders.history.customer_order_history` | Orders & Tables / History | Customers / Customer Directory | Selected customer to Orders-owned current-branch order summary. | Future |
| Return and refund history link | Intention: Open Returns-owned customer return/refund status without initiating duplicate settlements Covers: Selected customer to Returns-owned current-branch references. | `returns.history.customer_return_history` | Returns & Refunds / History | Customers / Customer Directory | Selected customer to Returns-owned current-branch references. | Future |
| Admin customer import handoff | Intention: Reuse the existing local Customers CSV/XLSX importer. Covers: a Customer screen must not fork parsing or commits (Customer import request to DataImportPage / DataImportService / locally verified Owner or Manager transaction). | `admin.data_management.confirm_local_import` | Administration / Data Management | Customers / Customer Directory; Administration | Customer import request to DataImportPage / DataImportService / locally verified Owner or Manager transaction. | Implemented |
| Admin duplicate import check | Intention: Reuse the implemented importer matching by customer phone. Covers: broader cross-branch collision policy still needs review (Admin-import preview to existing local record matcher, then safe upsert). | `admin.data_management.duplicate_record_check` | Administration / Data Management | Customers / Customer Directory; Administration | Admin-import preview to existing local record matcher, then safe upsert. | Implemented |
| Reviewed duplicate profile merge & QR customer self-registration intake | Intention: Support supervised duplicate profile consolidation and opt-in QR onboarding drafts. Covers non-destructive audited merging of duplicate branch customer profiles (preserving invoice/loyalty/credit links) and validating customer-scanned QR registration requests. | `customers.customer_directory.reviewed_profile_merge` | Customers / Customer Directory | Customers; Administration; Communication & Engagement | Manual collision review to non-destructive, audited merge workflow. | Future |

### 3. Customer Groups

**Purpose:** Own customer relationship group definitions, segmentation and assignments, not sale pricing or discount calculation.  
**Display items:** VIP, Regular, Retail, Wholesale, branch-defined groups, membership labels, assignment controls, safe filters, eligible counts.  
**Visibility key:** `customers.customer_groups` (**Proposed**; 0 hides tab, all entry points and actions; 1 still requires local owner-function authorization).  
**Customer page implementation:** Not implemented in the inspected `customers/` folder. Cross-owned Implemented rows describe verified shared services only.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Customer group CRUD, member counts, search/filter & staff group notes | Intention: Define and manage branch-local customer relationship groups without altering historical invoice prices. Covers viewing the groups workspace, creating/editing/archiving groups, counting distinct branch members, filtering customers by group, and recording staff-only group notes. | `customers.customer_groups.create_group` | Customers / Customer Groups | Customers; Customer Directory; Sales & Billing; Overview; Communication & Engagement | Validated group name to local grouping metadata. | Proposed |
| Group membership assignment, VIP/inactive segmentation & smart segments | Intention: Assign customers to relationship segments and evaluate dynamic activity groups. Covers attaching/removing customer group memberships, maintaining VIP relationship labels, projecting inactive customer segments, and evaluating rule-based smart segments. | `customers.customer_groups.assign_group` | Customers / Customer Groups | Customers; Sales & Billing; Loyalty & Rewards; Communication & Engagement; Reports & Analytics | Scoped customer selection and group ID to local assignment. | Proposed |
| Retail and wholesale classification | Intention: Assign non-exclusive retail/wholesale tags. Covers: pricing rules remain Sales-owned (Group assignment to optional billing context, never implicit price override). | `customers.customer_groups.retail_and_wholesale_classification` | Customers / Customer Groups | Customers; Sales & Billing | Group assignment to optional billing context, never implicit price override. | Proposed |

### 4. Loyalty & Rewards

**Purpose:** Own the customer rewards ledger and eligibility, while Sales retains pricing, invoices and transaction posting.  
**Display items:** Points balance, earn/redeem rules, tier badge, eligibility, history, expiry, offers and referral visibility.  
**Visibility key:** `customers.loyalty_rewards` (**Proposed**; 0 hides tab, all entry points and actions; 1 still requires local owner-function authorization).  
**Customer page implementation:** Not implemented in the inspected `customers/` folder. Cross-owned Implemented rows describe verified shared services only.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Loyalty workspace, program rules, points balance/expiry, tier badge & history | Intention: Govern branch loyalty rules and display each customer's reward ledger and tier status. Covers configuring versioned earn/redeem rules, computing available/redeemed/expired points, displaying tier badges and approaching expiry notices, and listing chronological reward events. | `customers.loyalty_rewards.loyalty_program_rules` | Customers / Loyalty & Rewards | Customers; Sales & Billing; Administration; Feedback & Insights; Communication & Engagement; Customer Groups | Approved local reward settings to deterministic calculation. | Proposed |
| Earn points on eligible sale | Intention: Grant points once for an eligible posted Sales bill using a unique owner reference Covers: Sales-owned accepted invoice reference to validated local reward award and sync queue. | `customers.loyalty_rewards.earn_points_on_eligible_sale` | Customers / Loyalty & Rewards | Customers; Sales & Billing | Sales-owned accepted invoice reference to validated local reward award and sync queue. | Proposed |
| Reverse points for return or void | Intention: Reverse only the portion attributable to an approved Sales reversal or Returns event Covers: Owner-issued posted correction reference to idempotent loyalty reversal. | `customers.loyalty_rewards.reverse_points_for_return_or_void` | Customers / Loyalty & Rewards | Customers; Returns & Refunds; Sales & Billing | Owner-issued posted correction reference to idempotent loyalty reversal. | Proposed |
| Reward redemption eligibility, benefit preview, point redemption & manual correction | Intention: Validate and consume loyalty points during billing and permit audited manager adjustments. Covers checking point balance/expiry/rules, previewing draft bill reward benefits, consuming points once on checkout (while Sales posts the bill discount), and recording explained manual point corrections. | `customers.loyalty_rewards.redeem_points` | Customers / Loyalty & Rewards | Customers; Sales & Billing; Administration | Authorized redemption decision to reward movement plus Sales-owned bill adjustment. | Proposed |
| Tier offer eligibility, referral reward tracking & cross-channel loyalty | Intention: Evaluate customer-specific loyalty offers, referral awards, and future cross-channel redemptions. Covers determining eligible tier/group campaigns for billing/engagement, tracking deduplicated referral rewards, and supporting future multi-channel point reconciliation. | `customers.loyalty_rewards.customer_specific_offer_eligibility` | Customers / Loyalty & Rewards | Customers; Sales & Billing; Communication & Engagement; Future Integration: Booking platform | Customer tier and branch campaign rules to eligible offers. | Proposed |

### 5. Credit & Dues

**Purpose:** A linked customer-facing view of the separately owned Credit & Dues domain; it must not own receivable, collection or settlement processing.  
**Display items:** Customer current-branch outstanding, credit limit, due-date indicators, local statement links, reminders and guarded handoffs. All credit business keys below are provisional pending the Credit module contract.  
**Visibility key:** `customers.credit_dues` (**Proposed**; 0 hides tab, all entry points and actions; 1 still requires local owner-function authorization).  
**Customer page implementation:** Not implemented in the inspected `customers/` folder. Cross-owned Implemented rows describe verified shared services only.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Credit linked tab | Intention: Open a permission-gated navigation surface only when Customer and Credit entitlements both allow it Covers: Local customer identity plus effective credit module/submodule permissions to linked tab. | `customers.credit_dues.credit_linked_tab` | Customers / Credit & Dues | Customers; Credit & Dues | Local customer identity plus effective credit module/submodule permissions to linked tab. | Proposed |
| Current outstanding balance | Intention: Display Credit-owned customer outstanding by verified current-branch customer reference Covers: Credit-owned current-branch ledger to read-only balance. | `credit.accounts.customer_outstanding` | Credit & Dues / Customer Credits & Supplier Dues | Customers / Credit & Dues; Dashboard | Credit-owned current-branch ledger to read-only balance. | Future |
| Credit limit view | Intention: Display Credit-approved customer credit limit and availability. Covers: Customer cannot change the limit (Credit-owned approved limit to read-only customer badge). | `credit.accounts.customer_credit_limit` | Credit & Dues / Customer Credits & Supplier Dues | Customers / Credit & Dues; Sales & Billing | Credit-owned approved limit to read-only customer badge. | Future |
| Due date and ageing | Intention: Show approved due dates and overdue buckets from Credit. Covers: no independent ageing engine (Credit-owned due schedule to local read-only ageing display). | `credit.accounts.customer_due_ageing` | Credit & Dues / Customer Credits & Supplier Dues | Customers / Credit & Dues; Reports & Analytics | Credit-owned due schedule to local read-only ageing display. | Future |
| Customer credit statement | Intention: Open Credit-owned itemized statement with branch-scoped invoice and settlement references Covers: Customer ID and active branch to Credit-owned statement. | `credit.accounts.customer_statement` | Credit & Dues / Customer Credits & Supplier Dues | Customers / Credit & Dues | Customer ID and active branch to Credit-owned statement. | Future |
| Credit invoice source | Intention: Follow the Sales-owned credit bill to its accepted invoice without editing billing in Customers Covers: Sales-approved invoice reference to Credit receivable creation. | `sales.billing.create_credit_bill` | Sales & Billing / Billing | Customers / Credit & Dues; Credit & Dues | Sales-approved invoice reference to Credit receivable creation. | Future |
| Collection entry | Intention: Navigate to Credit-owned debt collection, with Cash Handling responsible for payment recording Covers: Credit collection intent to Cash-owned confirmed payment and Credit ledger allocation. | `credit.collections.record_customer_collection` | Credit & Dues / Collections | Customers / Credit & Dues; Cash Handling | Credit collection intent to Cash-owned confirmed payment and Credit ledger allocation. | Future |
| Customer payment allocation | Intention: Display allocation and settlement result owned by Credit, not a Customer-written balance Covers: Confirmed Cash reference to Credit-owned due allocation. | `credit.collections.allocate_customer_payment` | Credit & Dues / Collections | Customers / Credit & Dues; Cash Handling | Confirmed Cash reference to Credit-owned due allocation. | Future |
| Due reminder action | Intention: Use Credit-owned overdue reason, with Customer consent and communication policy checked before sharing Covers: Credit follow-up eligibility plus consent to user-initiated message handoff. | `credit.follow_up.customer_due_reminder` | Credit & Dues / Follow-up | Customers / Credit & Dues; Communication & Engagement | Credit follow-up eligibility plus consent to user-initiated message handoff. | Future |
| Credit restriction badge | Intention: Display Credit-owned hold/release status at customer selection. Covers: no second limit engine (Local Credit policy to warning badge and permitted Sales action). | `credit.accounts.customer_credit_status` | Credit & Dues / Customer Credits & Supplier Dues | Customers / Credit & Dues; Sales & Billing | Local Credit policy to warning badge and permitted Sales action. | Future |
| Limit change request | Intention: Hand off a manager-authorized credit limit change to Credit's approval workflow Covers: Customer request and local permission to Credit-reviewed limit decision. | `credit.accounts.credit_limit_change_request` | Credit & Dues / Customer Credits & Supplier Dues | Customers / Credit & Dues | Customer request and local permission to Credit-reviewed limit decision. | Future |
| Credit settlement and write-off | Intention: Use Credit-owned authorized close/write-off or dispute workflow. Covers: never call a generic Customer edit (Credit-approved settlement to Cash confirmed posting and ledger status). | `credit.collections.settle_customer_due` | Credit & Dues / Collections | Customers / Credit & Dues; Cash Handling; Reports | Credit-approved settlement to Cash confirmed posting and ledger status. | Future |
| Credit dispute handoff | Intention: Refer contested amounts to Credit without modifying posted Sales or Returns transactions Covers: Customer complaint reference to Credit-owned dispute state. | `credit.follow_up.dispute_customer_due` | Credit & Dues / Follow-up | Customers / Credit & Dues; Feedback & Insights | Customer complaint reference to Credit-owned dispute state. | Future |
| Credit note or refund reference | Intention: View Returns-owned adjustment only after Returns accepts it. Covers: Credit reflects the resulting due (Returns-approved adjustment to Credit-owned outstanding recalculation). | `returns.refunds.credit_balance_adjustment_handoff` | Returns & Refunds / Refunds | Customers / Credit & Dues; Credit & Dues | Returns-approved adjustment to Credit-owned outstanding recalculation. | Future |

### 6. Communication & Engagement

**Purpose:** Own customer consent and relationship communications; invoice generation remains in Sales and due-collection messaging remains in Credit.  
**Display items:** Contact consent, channel/language preferences, greetings, template previews, manual WhatsApp/SMS share, opt-outs and message history.  
**Visibility key:** `customers.communication_engagement` (**Proposed**; 0 hides tab, all entry points and actions; 1 still requires local owner-function authorization).  
**Customer page implementation:** Not implemented in the inspected `customers/` folder. Cross-owned Implemented rows describe verified shared services only.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Communication consent capture, opt-out withdrawal, channel preference & DNC override | Intention: Enforce explicit customer communication consent and opt-out governance across all modules. Covers recording purpose/channel opt-in with actor and date, processing immediate opt-out withdrawal or Do-Not-Contact suppression, and storing preferred contact channels (WhatsApp/SMS). | `customers.communication_engagement.record_communication_consent` | Customers / Communication & Engagement | Customers; Overview; Customer Directory; Loyalty & Rewards; Feedback & Insights; Administration / Access & Security | Explicit customer opt-in to protected local permission state. | Proposed |
| Greeting & offer template management, birthday/festival drafts & pre-send preview | Intention: Prepare personalized, consent-gated customer greetings and group offer announcements. Covers managing branch-approved message templates with safe variable substitution, preparing birthday/festival/offer drafts for opted-in customers, and showing exact recipient/text preview before sharing. | `customers.communication_engagement.greeting_template_management` | Customers / Communication & Engagement | Customers; Administration; Overview; Customer Groups; Loyalty & Rewards; Sales & Billing | Local approved template text and allowed customer fields to preview. | Proposed |
| Manual WhatsApp/SMS share handoff, interaction log & future campaign delivery | Intention: Execute user-controlled device message sharing and log outreach history without claiming unverified delivery. Covers launching OS WhatsApp/SMS composers for consented drafts, logging local interaction history, and supporting future approved campaign scheduling/delivery receipts. | `customers.communication_engagement.manual_whatsapp_sharing` | Customers / Communication & Engagement | Customers; Sales & Billing; Feedback & Insights; Future Integration: Messaging delivery; Future Integration: SMS/WhatsApp provider | Approved text to OS share interface, with user-controlled external send. | Proposed |
| Invoice WhatsApp text handoff | Intention: Reuse Sales-owned invoice rendering and sharing instead of maintaining a Customer invoice template Covers: Selected posted invoice to Sales-owned formatted content and user share intent. | `sales.history.share_text_invoice` | Sales & Billing / Billing | Customers / Communication & Engagement; Sales | Selected posted invoice to Sales-owned formatted content and user share intent. | Future |
| Credit due-message handoff | Intention: Request a Credit-owned reminder and verify Customer-owned consent before a manual share Covers: Credit outstanding reference and customer consent to guarded draft. | `credit.follow_up.customer_due_reminder` | Credit & Dues / Follow-up | Customers / Communication & Engagement; Credit | Credit outstanding reference and customer consent to guarded draft. | Future |

### 7. Feedback & Insights

**Purpose:** Own relationship feedback, complaint follow-up and lightweight current-branch retention indicators; defer advanced analysis to Reports.  
**Display items:** Feedback ratings/notes, issue categories, complaint workflow, preference history, visit-frequency snapshot, retention flags and reports links.  
**Visibility key:** `customers.feedback_insights` (**Proposed**; 0 hides tab, all entry points and actions; 1 still requires local owner-function authorization).  
**Customer page implementation:** Not implemented in the inspected `customers/` folder. Cross-owned Implemented rows describe verified shared services only.

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Customer feedback & satisfaction rating capture, history & interest context | Intention: Capture and review customer service ratings and comments linked to branch transactions. Covers opening the feedback workspace, recording ratings/comments with date and source, browsing chronological feedback history, and viewing customer product/service preferences. | `customers.feedback_insights.record_customer_feedback` | Customers / Feedback & Insights | Customers; Overview; Orders & Tables; Sales & Billing; Reports & Analytics; Customer Directory; Orders | Local customer identity and permitted feedback input to current-branch record. | Proposed |
| Complaint registration, staff assignment, status tracking, escalation & resolution | Intention: Manage customer service complaints from intake through resolution or Manager escalation. Covers registering sale/order-linked complaints, assigning responsible branch staff, tracking open/in-progress/resolved states, setting follow-up reminders, and recording resolution notes (delegating refunds to Returns). | `customers.feedback_insights.create_complaint` | Customers / Feedback & Insights | Customers; Sales & Billing; Orders & Tables; Employees; Overview; Returns & Refunds; Administration; Communication & Engagement | Customer-submitted issue to local case linked by valid owner references. | Proposed |
| Customer visit frequency | Intention: Show the selected customer's count of qualified current-branch visits. Covers: exclude voided activity (Sales-owned posted activity references to lightweight local frequency metric). | `customers.feedback_insights.customer_visit_frequency` | Customers / Feedback & Insights | Customers; Sales & Billing | Sales-owned posted activity references to lightweight local frequency metric. | Proposed |
| Customer recency/repeat indicators, local retention summary & data minimization review | Intention: Provide lightweight branch retention indicators and support privacy retention reviews. Covers displaying last-purchase recency and repeat-visitor flags, summarizing active-branch retention health, and reviewing personal data retention/erasure requests without deleting financial audit records. | `customers.feedback_insights.customer_retention_summary` | Customers / Feedback & Insights | Customers; Communication & Engagement; Overview; Reports & Analytics; Administration / Access & Security | Current-branch repeat and inactivity projections to overview summary. | Proposed |
| Advanced customer analytics | Intention: Open Reports-owned cohorts, revenue segments and retention trends only when its feature is authorized Covers: Current branch customer references to Reports-owned metrics and export. | `reports.customers.customer_retention_analysis` | Reports & Analytics / Customers | Customers / Feedback & Insights; Reports | Current branch customer references to Reports-owned metrics and export. | Future |

## C. Cross-Module Dependency Matrix

The following 27 rows document distinct owner/consumer interactions. **Provisional owner keys** (especially `credit.*`, `cash.*`, `reports.*`, `orders.*`, `returns.*`, and some Sales functions) must be reconciled with the owner's approved feature catalog before implementation; do not create duplicate keys under `customers.*`.

| Canonical function key | Function owner | Consumers / cross-module links | Expected interaction |
| --- | --- | --- | --- |
| `customers.customer_directory.add_customer` | Customers / Customer Directory | Sales & Billing; Orders & Tables; Administration | Owner creates a branch-scoped profile locally; consumers select it, not recreate it. |
| `customers.customer_directory.name_and_phone_search` | Customers / Customer Directory | Sales & Billing; Orders & Tables | Provide scoped, normalized identity lookup to bill/order customer picker. |
| `customers.customer_directory.tax_identity` | Customers / Customer Directory | Sales & Billing | Expose only approved GST data to the Sales-owned invoice. |
| `customers.customer_directory.addresses_and_preferred_address` | Customers / Customer Directory | Orders & Tables; Sales & Billing | Provide permitted address snapshot; Orders owns fulfillment. |
| `customers.customer_groups.retail_and_wholesale_classification` | Customers / Customer Groups | Sales & Billing | Supply group label; Sales alone owns effective price/discount calculation. |
| `customers.loyalty_rewards.earn_points_on_eligible_sale` | Customers / Loyalty & Rewards | Sales & Billing; Returns & Refunds | Award once from posted Sales reference; reverse on approved return/void. |
| `customers.loyalty_rewards.redeem_points` | Customers / Loyalty & Rewards | Sales & Billing | Validate and consume points; Sales posts billing impact. |
| `customers.loyalty_rewards.customer_specific_offer_eligibility` | Customers / Loyalty & Rewards | Sales & Billing; Communication & Engagement | Offer eligibility used without duplicating invoice discount posting. |
| `customers.communication_engagement.record_communication_consent` | Customers / Communication & Engagement | Customer Directory; Credit; Sales & Billing | Evaluate purpose/channel consent before any customer-facing message. |
| `customers.communication_engagement.manual_whatsapp_sharing` | Customers / Communication & Engagement | Sales & Billing; Feedback & Insights | Prepare customer relationship text for explicit device-side share. |
| `customers.feedback_insights.create_complaint` | Customers / Feedback & Insights | Orders & Tables; Returns & Refunds | Record issue; related order/return owner performs its own action. |
| `customers.feedback_insights.customer_visit_frequency` | Customers / Feedback & Insights | Sales & Billing; Reports & Analytics | Read posted local Sales references; Reports owns detailed analysis. |
| `admin.data_management.confirm_local_import` | Administration / Data Management | Customers / Customer Directory; Suppliers; Employees | Existing import handles verified local CSV/XLSX preview and commit. |
| `admin.data_management.duplicate_record_check` | Administration / Data Management | Customers / Customer Directory | Reuse importer identity matching while resolving branch-scope conflict. |
| `sales.history.customer_purchase_history` | Sales & Billing / History | Customers / Customer Directory; Reports | Read branch-limited invoice history via Sales owner, not Customer engine. |
| `orders.history.customer_order_history` | Orders & Tables / History | Customers / Customer Directory; Feedback & Insights | Read customer-linked local orders under Orders ownership. |
| `returns.history.customer_return_history` | Returns & Refunds / History | Customers / Customer Directory; Credit | Read return status and posted adjustment; Returns retains lifecycle ownership. |
| `sales.billing.create_credit_bill` | Sales & Billing / Billing | Credit & Dues; Customers / Credit & Dues | Sales posts credit bill and passes receivable reference to Credit. |
| `credit.accounts.customer_outstanding` | Credit & Dues / Customer Credits & Supplier Dues | Customers / Credit & Dues; Dashboard | Credit supplies current-branch outstanding balance; Customers displays only. |
| `credit.collections.record_customer_collection` | Credit & Dues / Collections | Customers / Credit & Dues; Cash Handling | Credit owns collection allocation; Cash owns confirmed payment posting. |
| `credit.follow_up.customer_due_reminder` | Credit & Dues / Follow-up | Customers / Credit & Dues; Communication & Engagement | Credit owns due reason; Customer consent gates share. |
| `returns.refunds.credit_balance_adjustment_handoff` | Returns & Refunds / Refunds | Credit & Dues; Customers / Credit & Dues | Accepted return/refund adjustment contributes to Credit balance recalculation. |
| `sales.history.share_text_invoice` | Sales & Billing / Billing | Customers / Communication & Engagement | Use Sales-generated WhatsApp invoice text; do not create second invoice formatter. |
| `reports.customers.customer_retention_analysis` | Reports & Analytics / Customers | Customers / Feedback & Insights; Dashboard | Reports owns deep retention/cohort breakdown and export. |
| `branches.overview.current_branch_identity` | Branches / Overview | Customers; all modules | Use active branch identity from locally verified activation; never a branch switcher. |
| `admin.access_security.access_denied_feedback` | Administration / Access & Security | Customers; all modules | Central access denial or plan upgrade feedback for disallowed direct invocation. |
| `employees.staff_directory.assignment_role_badge` | Employees / Staff Directory | Customers / Feedback & Insights | Read authorized current-branch staff assignment for complaint responsibility. |

### Shared future integration boundaries

- **Credit & Dues:** The separate Credit domain owns receivables, due dates, credit limit and allocation; a Customers credit-linked tab is a read-only consumer and gated navigation entry. Credit can be visible in the activated local module catalog even before a dedicated Credit Flutter page is approved.
- **Sales & Billing / Cash Handling:** Sales commits the sales invoice or credit bill; Cash commits genuine collections and reconciliations. Loyalty consumes posted references but never re-implements either transaction.
- **Returns & Refunds / Inventory & Stock:** Returns owns customer return decisions and payment adjustment; Inventory owns stock movements. Loyalty corrects only points corresponding to an authorized event.
- **Orders & Tables / Branches / Employees:** Orders uses current-branch customer details; Branches supplies only the activated branch context; Employees supplies current-branch staff identity for complaint assignment. No branch switcher or cross-branch aggregation is permitted in this POS.
- **Reports & Analytics / Dashboard:** Customers offers lightweight relationship cards. Advanced cohort, export, period comparison and report definitions belong to Reports; general branch KPIs belong to Dashboard.
- **Administration / SystemSync / SyncEngine:** Administration retains existing Customers bulk import and access settings. SystemSync distributes effective modules/features/plan/roster; SyncEngine transports permitted local changes. No new server endpoint or direct hosted-database customer processing is approved.
- **Future customer booking / online channels:** Self-registration, booking-service customer identity, web loyalty and automated messaging require a separately approved identity, consent, device and offline reconciliation design.

## D. Functional Acceptance Criteria (for a later separately approved implementation)

1. All seven proposed tabs render only after explicit implementation approval and only when the effective Customer module and relevant local feature/role/plan/device entitlements permit them; hidden commands are also rejected on direct call.
2. Every Customer list, profile, lookup, metric, reward, note, history and communication uses only the activated authorized branch, including when supplied an arbitrary foreign ID or imported/QR value.
3. On Android and Windows, a valid local Customer operation succeeds without internet once the device is activated and authorized; later sync retries do not create duplicates or change another branch.
4. Customers displays no fake invoices, credit balances, refund approvals, cash collections or deep analytics. Every linked action invokes one verified owner function and original canonical key.
5. Existing Administration customer import remains the only batch import execution engine; a Customers screen can deep-link to it but must not fork its validation, role gate, quota or transaction logic.
6. Disabling any module, submodule or function hides every corresponding chart, button, menu, quick action and navigation path; a stale route or direct service invocation is denied safely with a role/plan-specific explanation.
7. Customer phone duplicates must be reviewed without leaking or mutating another branch's profile. Conflicting tenant-wide import behavior is resolved before claiming the requirement is satisfied.
8. Loyalty awards/redemptions/reversals are durable, uniquely referenced and balance-consistent across voids, returns, retries and later sync. Purchase and settlement ownership stays with Sales/Cash/Returns/Credit.
9. Outgoing greetings, offers and reminders require appropriate consent, allow opt-out, show a reviewable text draft, and never claim delivery without a verified receipt.
10. Shared navigation keeps Overview fixed first; active swiped tab remains visible in the strip, long labels do not clip, and five-second idle hide/user-scroll reveal uses the existing UI Kit behavior.
11. Access-protected birthdates, phone numbers, notes, tax details and complaint history are minimized, masked and audited according to finalized role rules.
12. Functional tests, privacy checks, device UI checks and branch-isolation tests must be performed separately when Customer code is authorized; this Markdown change alone does not satisfy them.

## E. Open Decisions / Conflicts / Needs Verification

| ID | Unresolved decision or reference | Status |
| --- | --- | --- |
| NV-01 | Customer `customers.*` function keys and submodule identifiers are proposed. The current effective `app_features` catalog may not contain them; verify the actual catalog and naming rules before implementation. | Needs Verification |
| NV-02 | Credit & Dues is a separately managed Hosting feature group and is not one of the 15 committed direct feature folders. Its proposed `credit.*` submodules and function keys are not yet an approved implementation contract. | Needs Verification |
| NV-03 | Current module JSON identifies `customers`; Hosting feature group labels may be `Customer`. Verify the effective canonical namespace and preserve existing legacy module-key compatibility. | Needs Verification |
| NV-04 | `DataImportService` currently matches imported customer phone numbers at tenant scope, while the latest POS requirement forbids cross-branch operational data. Define collision/duplicate handling without showing, editing or importing another branch's customer record. | Needs Verification |
| NV-05 | `SalesService.customers()` accepts branch-unassigned shared profiles. Verify whether identity-only reuse is permitted; never expose the other branch's purchases, credit, loyalty, notes or transactions. | Needs Verification |
| NV-06 | No Customer screen, Customer-owned service, seven-tab binding or persisted Customers tab order exists in the inspected target folder. Documented UI remains a proposal. | Needs Verification |
| NV-07 | Customers profile field scope (DOB, GST, multiple addresses, custom fields, consent and notes), redaction policy, and minimum personal data retention are pending user approval. | Needs Verification |
| NV-08 | Customer Directory create/edit role matrix, manual merge permission, inactivity archive and change auditing need a finalized access policy. | Needs Verification |
| NV-09 | Group eligibility thresholds for VIP, regular, inactive and wholesale, and whether pricing is influenced by groups, must be agreed with Sales ownership. | Needs Verification |
| NV-10 | Reward earn/redeem ratio, points expiry, bill/return reversal behavior, caps, plan entitlement and offline conflict resolution require approval. | Needs Verification |
| NV-11 | WhatsApp/SMS provider policy, exact customer consent method, approved templates, language handling and delivery receipts are not verified. | Needs Verification |
| NV-12 | Customer QR registration and cross-channel loyalty are future integration concepts; no approved customer self-service onboarding contract was found. | Needs Verification |
| NV-13 | Credit account, follow-up and collections feature keys in this document are illustrative owner-scoped proposals, not proof of a Credit implementation or permission catalog. | Needs Verification |
| NV-14 | Sales, Orders, Returns, Cash, Reports and Credit full Functional Expectation documents were not all present on this branch; provisional cross-owned keys require owner-module reconciliation. | Needs Verification |
| NV-15 | Exact historical transcripts and links for all 15 other module conversations were not available; their high-level decisions were cross-checked against available project context and committed module documents. | Needs Verification |
| NV-16 | Customer analytics definitions (eligible visit, new/regular/inactive, repeat-rate denominator, reporting interval, complaint SLA) require business sign-off. | Needs Verification |
| NV-17 | No Flutter analyzer, unit tests, Android device test, Windows app test or real device-feature activation was run for this documentation-only update. | Needs Verification |

### Ownership resolution notes

- **Credit naming conflict:** The initial Customers conversation listed `Credit & Dues` as one of seven Customer tabs, while subsequent module design gives Credit an independent owner and feature group. This document retains the seventh-tab count and wording by making `customers.credit_dues` a permission-gated link/presentation surface, without assigning credit business logic to Customers.
- **Legacy ID versus feature label:** `Customers.json` uses `customers`. The separate Administration documentation uses the proposed `admin.*` namespace even though its module ID is `administration`. Customer keys use the *verified current module ID* `customers.*` for consistency; actual Hosting feature-code mapping must be checked before registration.
- **Cross-branch profile conflict:** An earlier profile-sharing concept cannot override the later explicit single-active-branch POS rule. No cross-branch sales, loyalty, credit, communication, reports or identity lookup is authorized merely because customers belong to the same tenant.
- **Module inventory:** The existing feature folder set contains 15 direct business modules, but the latest hosted feature-group design can add Credit to local config without creating a new folder. No folder creation is authorized by this document.

## F. Source References

### GitHub source inspected on `v1.0.1`

- `.ai/AGENT_RULES.md` — strict approved-path discipline, direct feature folders, reuse and local-first controls.
- `.ai/PROJECT_CONTEXT.md` — approved branch isolation, 15 direct folder structure, System Sync and unfiltered hosted feature-group registration including the separate Credit group.
- `lib/core/database/Data Inject/Modules/Customers.json` — exact registered local module seed ID `customers`; no Customer submodule metadata present.
- `lib/features/customers/.gitkeep` — existing empty Customer implementation folder, verified before documentation.
- `lib/app.dart`; `lib/core/common/app_data_provider.dart`; `lib/core/database/app_database.dart` — activated module navigation, feature reads and branch context.
- `lib/core/system_sync/system_sync.dart`; `lib/core/common/sync_engine.dart` — configuration distribution versus queued business synchronization.
- `lib/ui_kit/sub_module_navigation.dart` — shared tab swipe, Overview pin, active-tab autoscroll and idle behavior.
- `lib/features/administration/data_import_page.dart`; `lib/features/administration/data_import_service.dart`; `lib/features/administration/data_management_page.dart` — existing Customers dataset bulk-import engine, scope and access controls.
- `lib/features/sales/sales_service.dart`; `lib/features/sales/sales_page.dart` — current local Sales customer picker and posted invoice ownership.
- `lib/features/administration/Functional Expectation.md`; `lib/features/branches/Functional Expectation.md`; `lib/features/employees/Functional Expectation.md` — committed ownership and permission cross-references.
- `lib/features/orders/orders_service.dart`; `lib/features/inventory/inventory_service.dart` — existing owner-module code references; no Customer implementation inferred.

### Conversation decisions cross-referenced

- **Customer Module Development (current conversation, 21 November 2026):** Seven proposed submodules and explicit boundaries between Customer relationship data and Sales, Cash, Orders, Returns, Administration and Reports.
- **Credit & Dues Module Development / module planning (21 November 2026):** Credit as a separate receivable/collection owner rather than a second Customer ledger.
- **Dashboard and Branches discussions (21 November 2026):** strict single-branch POS scope; no all-branches filtering, operational comparison or foreign branch import.
- **Administration; Sales & Billing; Orders & Tables; Inventory & Stock; Employee; Reports & Analytics; Cash Handling; Returns & Refunds; Suppliers and System Sync discussions:** owner-level integration context. The exact complete transcripts/links for all discussions were not available for independent verification.
- **Shared Sub Module Template discussion (21 November 2026):** fixed Overview first, active tab auto-scroll, content-driven hide and five-second idle behavior.
- **Earlier global customer/profile and WhatsApp text invoice discussions:** treated only as background where they do not conflict with later branch isolation and single-owner rules.

## G. Documentation Scope and Counts

- **Submodules:** 7 proposed; **implemented Customers submodules:** 0.
- **Functional table entries:** 48; **distinct canonical keys referenced:** 47; **Customer-owned functions:** 27; **cross-owned function references:** 21.
- **Implemented cross-owned rows:** 2; **Proposed rows:** 26; **Future rows:** 20.
- **Cross-module dependency matrix:** 27 interactions; **unresolved items:** 17.
- **Changes authorized by this task:** create or update only this Markdown document. No source, database, feature configuration, hosting, API, tests or directory modifications.
