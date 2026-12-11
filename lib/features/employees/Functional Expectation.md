# KALLAH POS — Employee Management Module: Functional Expectation

> **Document purpose:** Functional expectation and ownership reference only. This documentation-only authorization does **not** approve Dart implementation, SQLite/hosting schema changes, API work, feature catalog writes or new folders.
>
> **Repository:** `mani-baskar/App_Kallah_POS` · **Target branch:** `v1.0.1` · **Existing target folder:** `lib/features/employees/` · **Module ID:** `employees` · **Review date:** 2026-11-21.

## A. Module Overview

**Module:** Employees (Employee Management).  
**Purpose:** Manage the complete working life of an employee within the single authorized active POS branch: staff profiles, attendance and shifts, leave, salary/payroll, incentives/performance and protected staff records. Other modules receive authorized references or aggregates; they do not each implement separate employee, salary or attendance services.

**Total proposed submodules:** **7**. **Existing implemented Employee submodules:** **0**; the `lib/features/employees/` folder currently contains only `.gitkeep`. The seven names below are the **latest discussed proposal**, not an independently verified implementation approval.

| Order | Submodule | Visibility key (proposed) | Verified implementation |
|---|---|---|---|
| 1 | Overview | `employees.overview` | Not implemented in Employees |
| 2 | Staff Directory | `employees.staff_directory` | Not implemented in Employees |
| 3 | Attendance & Shifts | `employees.attendance_shifts` | Not implemented in Employees |
| 4 | Leave Management | `employees.leave_management` | Not implemented in Employees |
| 5 | Salary & Payroll | `employees.salary_payroll` | Not implemented in Employees |
| 6 | Incentives & Performance | `employees.incentives_performance` | Not implemented in Employees |
| 7 | Staff Documents & History | `employees.documents_history` | Not implemented in Employees |

**Existing integration evidence (verified):** The bundled module metadata `lib/core/database/Data Inject/Modules/Employees.json` declares `id: employees`, title `Employees`, and default `status: enable`. This is module metadata, **not** proof of a working Employee screen. `lib/features/administration/data_import_service.dart` already supports **Employees** and **Staff** CSV/XLSX onboarding rows; it writes branch-linked local profiles and is **not** a login-role-provisioning API. `lib/core/common/app_data_provider.dart` exposes locally activated SQLite modules/features and branch roster reads. `lib/core/database/app_database.dart` exposes branch roster/catalog access. `lib/ui_kit/sub_module_navigation.dart` already provides common submodule navigation and Overview-first behavior. None of those observations verifies Employee-specific screens, payroll, attendance, leave, document storage, function-key seeding or access enforcement.

### Status definitions

- **Implemented:** Relevant behavior actually exists in inspected code. If a row belongs to another module, this does **not** mean an Employee UI for it exists.
- **Proposed:** A functional expectation to be implemented only after separately approved design and files.
- **Future:** Deferred work needing new policy, privacy, domain, security or integration approval.
- **Needs Verification:** Conflicting documentation, incomplete source coverage or missing proof; never reinterpret as implemented.

### Shared feature-key, access and local-first contract

1. **Module visibility:** Use the effective local SQLite `app_modules` registry (user-facing “modules”), with exact module ID `employees`: `0` = hidden; `1` = eligible to display. Activation-time JSON is a preview/fallback; after activation, the local SQLite catalog is authoritative for runtime navigation.
2. **Submodule visibility:** Resolve `employees.<submodule>` through the effective local `app_features` registry (user-facing “features”) and local actor/plan authorization. **Proposed** keys are not asserted to exist in the live feature catalog.
3. **Function visibility:** The canonical pattern is `employees.<submodule>.<snake_case_function>`, except for explicitly cross-owned functions such as `admin.data_management.confirm_local_import`. Value `0` hides/disables **all** buttons, menus, options, charts, shortcuts, actions, deep links and entry points belonging to the function; value `1` is not automatic permission to invoke it. Disabled child functions must also disappear from parent summaries/quick links.
4. **Direct access:** Validate effective module, submodule, function, locally cached role, device, tenant, authorized branch and plan entitlements **again** at the service boundary. A crafted route, stale widget state, CSV value, QR or deep link must not bypass validation. Deny safely and use the centralized access-denied/upgrade message where appropriate; never leak protected data.
5. **Single owner:** Every business action has one canonical feature key. A consumer's button or chart must call the owner's function and retain its key; do **not** create consumer aliases for Sales transactions, Cash payments, Expenses accounting, Branches assignment, Administration access, or credit settlement.
6. **Branch scope:** All reads/writes and aggregates must use the device's activated authorized **active `branch_id`** from local SQLite. No other branch's staff, pay, attendance, operations, sales or reports may be displayed, imported, queried or synchronized to this POS. No all-branches filters, comparisons, staff directory peeks or cross-branch dashboards. A future cross-branch transfer is only an exceptional, centrally approved request with minimal destination identity and never foreign operational data.
7. **Offline-first:** All employee business processing is durable in local SQLCipher SQLite. Existing local sync queue transports allowed events later; network loss must not block a valid local business action. Hosting is limited to authorized synchronization/backup relay and centrally managed configuration distribution; it is not a runtime employee/payroll query engine. Offline permission decisions fail closed when required authoritative cached policy is unavailable.
8. **Separation of identities:** A business employee profile, login identity, role assignment, branch allocation and device authorization are distinct concerns. Roles remain **Employee, Senior Employee, Manager, Owner**; Administration governs access; Branches governs assignment. Creating or importing a profile never grants an elevated role or login.
9. **UI reuse:** Reuse `UiSubModuleNavigation` and shared app theme/navigation. Overview has fixed first position and cannot be reordered; the active scrolled/swiped tab remains visible, with existing five-second inactivity hide and activity reveal behavior where supported. Do not build separate navigation components. Submodules and functions set to `0` are excluded from navigation, not just painted disabled.
10. **Plan boundaries:** Staff headcount limit and device limit are independent. Reuse approved local plan/cap and role policies; no assumed Mini/Silver/Gold/Diamond staff numbers. Protect compensation, photos, ID proofs and payslips by purpose, field-level need and approved retention; no raw biometrics, credentials or encryption keys in employee exports.
11. **Schema exclusion:** No table/column prescriptions, `CREATE`/`ALTER` statements, hosting migrations, API designs or schema assumptions are authorized by this document.

## B. Submodule Functional Tables

The tables define **UI/function responsibilities**, not promised implementations. They each share the authorization and local-first contract above. External owner keys in these tables are references, not Employee-owned replacements.

### 1. Overview

**Purpose:** Provide a privacy-aware current-branch workforce snapshot and navigation, not a cross-branch management dashboard or a substitute for Reports & Analytics.  
**Display items:** Current-branch staff count, on-duty/present/absent summary, attendance exceptions, shift coverage, leave approvals, payroll readiness and incentive indicators; permission-filtered shortcuts.  
**Submodule visibility key:** `employees.overview` (**Proposed**; hide all related entry points at `0`; validate access again at invocation).  

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Branch Staff Count | Intention: Count eligible active/currently assigned people for this device's authorized branch. Covers: exclude other branches and expired assignments (Active-branch roster and employment states → deduplicated count; never fetch another branch). | `employees.overview.branch_staff_count` | Employees / Overview | Branches / Overview; Dashboard; Employees | Active-branch roster and employment states → deduplicated count; never fetch another branch. | Proposed |
| Staffing Availability | Intention: Summarize staff available for scheduled duties, distinguishing absence, approved leave and unscheduled staff Covers: Current-branch shift plan + approved leave + attendance → readiness summary. | `employees.overview.staffing_availability` | Employees / Overview | Branches / Branch Performance; Dashboard; Orders & Tables | Current-branch shift plan + approved leave + attendance → readiness summary. | Proposed |
| Present and Absent Today | Intention: Show today's present, absent, leave and not-yet-due groups without mistaking missing future shifts for absences Covers: Local attendance + assigned shift window + leave calendar → computed buckets. | `employees.overview.present_absent_today` | Employees / Overview | Employees; Dashboard | Local attendance + assigned shift window + leave calendar → computed buckets. | Proposed |
| On-Duty Staff | Intention: Show employees currently clocked in for their scheduled duty, without using cash-session open/close as attendance Covers: Employee time punches + current shifts → on-duty list; cash shift remains Cash-owned. | `employees.overview.on_duty_now` | Employees / Overview | Employees; Orders & Tables | Employee time punches + current shifts → on-duty list; cash shift remains Cash-owned. | Proposed |
| Attendance Attention | Intention: Highlight unclosed punches, late arrivals and missing attendance for authorized review Covers: Attendance exception rules → actionable counts → Attendance & Shifts. | `employees.overview.attendance_attention` | Employees / Overview | Employees; Dashboard | Attendance exception rules → actionable counts → Attendance & Shifts. | Proposed |
| Pending leave counter, upcoming staff changes & permission-filtered shortcuts | Intention: Surface actionable HR review items and role-gated navigation on the Employees overview. Covers counting pending leave approvals, showing upcoming active-branch joinings/exits, and rendering shortcuts only to enabled and permitted Employee submodules. | `employees.overview.pending_leave_requests` | Employees / Overview | Employees; Branches / Staff Allocation | Local pending leave requests + manager permission → restricted pending count. | Proposed |
| Payroll Readiness | Intention: Indicate draft, ready-for-review and finalized pay periods. Covers: do not post a payment here (Payroll period state + approved inputs → aggregate readiness, not salary expenditure). | `employees.overview.payroll_readiness` | Employees / Overview | Employees; Cash Handling; Expenses | Payroll period state + approved inputs → aggregate readiness, not salary expenditure. | Proposed |
| Incentive Snapshot | Intention: Display authorized outstanding incentive calculations and approval counts, excluding private salary details for unauthorized roles Covers: Incentive workflow results → aggregate cards; detailed analysis belongs to Reports. | `employees.overview.incentive_snapshot` | Employees / Overview | Employees; Dashboard | Incentive workflow results → aggregate cards; detailed analysis belongs to Reports. | Proposed |

### 2. Staff Directory

**Purpose:** Own the current-branch employee's business profile and employment lifecycle, while consuming—not duplicating—Administration user/role policy and Branches staff assignment.  
**Display items:** Searchable roster, employee code, name, photo, contact summary, status, joining date, employment type, current assignment badge and safe actions.  
**Submodule visibility key:** `employees.staff_directory` (**Proposed**; hide all related entry points at `0`; validate access again at invocation).  

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Branch staff directory, search/filter & privacy-masked employee profile view | Intention: Browse and inspect active-branch employee profiles with field-level privacy controls. Covers paginated branch staff listing, search/filter by name, employee code, status, or role label, and viewing personal/employment details with sensitive fields masked. | `employees.staff_directory.employee_profile_view` | Employees / Staff Directory | Employees; Branches / Staff Allocation; Administration; Orders & Tables | Employee identity + current-branch membership + field-level policy → profile view. | Proposed |
| Create & edit employee profile, identity validation & employment terms | Intention: Maintain current-branch employee master records and employment terms without auto-granting login or security roles. Covers creating and updating staff profiles, validating unique employee codes/phones, and recording employment type, joining date, and job title. | `employees.staff_directory.employee_profile_create` | Employees / Staff Directory | Employees; Administration / Data Management; Salary & Payroll | Validated employee draft + current branch + approved staff quota → local record → sync queue. | Proposed |
| Staff deactivation/reactivation, plan seat precheck, photo & profile audit trail | Intention: Govern employee lifecycle transitions, plan headcount limits, and profile audit history. Covers marking resignation/termination while preserving historical transactions, validating hires/reactivations against plan staff limits, storing protected staff photos, and logging profile change history. | `employees.staff_directory.employee_profile_deactivate` | Employees / Staff Directory | Employees; Branches; Administration; Administration / License & Devices; Administration / Access & Security | Approved lifecycle event → historical identity retained; future access handled by Administration policy. | Proposed |
| Assignment and Role Badge | Intention: Show current branch allocation and one of four allowed role labels without editing the assignment or role policy Covers: Branches-owned effective assignment + Admin-owned role snapshot → read-only badges. | `employees.staff_directory.assignment_role_badge` | Employees / Staff Directory | Employees; Branches / Staff Allocation; Administration / Access & Security | Branches-owned effective assignment + Admin-owned role snapshot → read-only badges. | Proposed |
| Existing Employee/Staff Bulk Import (Admin-owned) | Intention: Use the already implemented Administration importer for Employees or Staff datasets. Covers: this is not an implemented Employee Directory button (DataImportService.inspect/commit → active-branch employee profile data; import authorization, validation and batch transaction remain Admin-owned). | `admin.data_management.confirm_local_import` | Administration / Data Management | Administration; Employees; Branches | DataImportService.inspect/commit → active-branch employee profile data; import authorization, validation and batch transaction remain Admin-owned. | Implemented |

### 3. Attendance & Shifts

**Purpose:** Maintain employee work-time evidence, planned shifts and attendance exceptions independently of Cash Handling's drawer/cashier shifts.  
**Display items:** Today board, planned duty roster, clock-in/out, worked time, breaks, shift coverage, late/missed-punch alerts and manager approval queue.  
**Submodule visibility key:** `employees.attendance_shifts` (**Proposed**; hide all related entry points at `0`; validate access again at invocation).  

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Today's attendance board, duty shift schedule, shift assignment & absence classification | Intention: Plan and monitor daily employee work shifts and attendance status independently of Cash drawer shifts. Covers viewing today's attendance board, displaying and assigning duty schedules (including cross-midnight shifts), and distinguishing true no-shows from holidays or approved leave. | `employees.attendance_shifts.today_attendance_board` | Employees / Attendance & Shifts | Employees; Dashboard; Orders & Tables; Branches; Leave Management | Local shift schedule + punch records + leave decisions → today's board. | Proposed |
| Employee clock-in / clock-out, late-arrival rule & duplicate punch protection | Intention: Record durable, tamper-resistant employee work-time intervals offline. Covers recording start and end punches for the active branch, evaluating lateness against assigned shift and grace rules, and preventing duplicate or overlapping open intervals. | `employees.attendance_shifts.clock_in` | Employees / Attendance & Shifts | Employees; Payroll; Orders & Tables; System Sync | Authorized local user/employee + branch + device clock → durable attendance event → sync. | Proposed |
| Shift swap requests, break tracking & optional QR/PIN attendance verification | Intention: Support advanced workforce scheduling flexibility, break duration tracking, and quick local punch verification. Covers employee shift-swap requests with manager approval, paid/unpaid break recording, and optional employee QR/PIN clock-in verification. | `employees.attendance_shifts.qr_pin_attendance` | Employees / Attendance & Shifts | Employees; Payroll; Administration / Access & Security | Approved local identity check → same canonical clock-in/out engine; no new attendance ledger. | Future |
| Missed-punch correction approval, overtime review & payroll attendance summary | Intention: Resolve attendance exceptions and produce verified worked-time summaries for payroll. Covers submitting missed-punch correction requests without erasing original punches, manager approval/rejection, reviewing eligible overtime hours, and aggregating period attendance for payroll. | `employees.attendance_shifts.attendance_period_summary` | Employees / Attendance & Shifts | Employees; Payroll; Administration / Access & Security; Salary & Payroll; Reports & Analytics | Approved effective attendance intervals → paid-day/hour summary. | Proposed |

### 4. Leave Management

**Purpose:** Own leave applications, current-branch approvals, balances and holiday interaction; provide approved leave states to attendance and payroll.  
**Display items:** Leave balance cards, requests list, calendar, holiday legend, approval queue and employee-facing request status.  
**Submodule visibility key:** `employees.leave_management` (**Proposed**; hide all related entry points at `0`; validate access again at invocation).  

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Leave balances, leave policy rules, team coverage calendar & branch holiday calendar | Intention: Provide visibility into employee leave entitlements and branch holiday/coverage schedules. Covers displaying accrued/used/remaining leave by type, reading branch leave policies and weekly-off/holiday calendars, and viewing team leave coverage. | `employees.leave_management.leave_balance` | Employees / Leave Management | Employees; Payroll; Administration / Business Settings; Attendance & Shifts; Orders & Tables | Approved leave policy + employee tenure + committed leave → entitlement balance. | Proposed |
| Leave request, overlap validation, manager approval/cancellation & payroll handoff | Intention: Manage the complete leave application lifecycle and supply approved leave units to payroll. Covers submitting full/partial-day leave requests, checking overlaps and shift coverage conflicts, Manager/Owner approval or cancellation, and passing approved unpaid leave to Payroll. | `employees.leave_management.leave_approval` | Employees / Leave Management | Employees; Attendance & Shifts; Payroll; Salary & Payroll; Expenses | Local role/feature verification + pending request → approved/rejected event → attendance/payroll inputs. | Proposed |
| Automated leave accrual/carry-forward & employee self-service leave status | Intention: Automate periodic leave entitlement accruals and support personal request tracking. Covers applying tenure/probation accrual and carry-forward rules and allowing authenticated staff to view their own leave requests and balances. | `employees.leave_management.leave_accrual` | Employees / Leave Management | Employees; Payroll | Approved policy + tenure and usage → entitlement movements and balances. | Future |

### 5. Salary & Payroll

**Purpose:** Own employee salary setup, salary calculations, pay periods, advances, deductions and payslips—not bank/cash transfer execution, accounting expense posting or role provisioning.  
**Display items:** Sensitive pay-period dashboard, salary components, approved attendance/leave inputs, advance balance, payroll review, finalized payslips and payment status.  
**Submodule visibility key:** `employees.salary_payroll` (**Proposed**; hide all related entry points at `0`; validate access again at invocation).  

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Salary structure setup, component view & branch payroll period configuration | Intention: Define role-protected employee compensation structures and open branch payroll cycles. Covers viewing and updating basic pay, allowances, and deduction terms with effective-date history and configuring branch pay period boundaries. | `employees.salary_payroll.salary_structure_edit` | Employees / Salary & Payroll | Employees; Administration / Access & Security; Staff Documents & History | Approved salary draft + effective date → local versioned compensation state. | Proposed |
| Payroll draft calculation: attendance, leave, overtime, incentives & deductions | Intention: Compute explainable gross-to-net draft payroll from approved workforce inputs before any money movement. Covers consuming approved attendance days/hours, paid/unpaid leave, overtime rates, approved incentives, and policy/advance deductions into a reviewable payroll draft. | `employees.salary_payroll.payroll_draft_preview` | Employees / Salary & Payroll | Employees; Expenses; Cash Handling; Attendance & Shifts; Leave Management; Incentives & Performance | Active salary terms + approved attendance/leave/incentives/advances → preview; no money moved. | Proposed |
| Salary advance request, outstanding balance ledger & payroll recovery schedule | Intention: Track employee salary advances and scheduled payroll deductions independently of Cash disbursement. Covers recording advance requests/approvals, tracking outstanding advance balances after Cash payout, and scheduling bounded payroll recovery deductions. | `employees.salary_payroll.salary_advance_request` | Employees / Salary & Payroll | Employees; Cash Handling; Credit & Dues (Future Integration); Payroll | Employee request + approved authority → pending/approved advance intent. | Proposed |
| Finalize & lock payroll, protected payslip view/export & controlled reopen workflow | Intention: Lock finalized payroll obligations for Cash/Expenses handoff and issue protected payslips. Covers idempotent period locking, generating role-protected payslips for viewing or secure export/share, and requiring audited compensating workflows for post-lock corrections. | `employees.salary_payroll.payroll_finalize_lock` | Employees / Salary & Payroll | Employees; Cash Handling; Expenses; Administration / Data Management | Approved draft + lock authorization → immutable finalized payroll summary → owner-module handoffs. | Proposed |
| Salary Payment Status | Intention: Read Cash Handling's confirmed disbursement reference and Expenses' recognized expense. Covers: avoid interpreting payroll finalization as payment (Finalized payroll obligation + Cash-owned posted transaction + Expense owner evidence → paid/part-paid/unpaid state). | `employees.salary_payroll.payroll_payment_status` | Employees / Salary & Payroll | Employees; Cash Handling; Expenses; Reports & Analytics | Finalized payroll obligation + Cash-owned posted transaction + Expense owner evidence → paid/part-paid/unpaid state. | Proposed |

### 6. Incentives & Performance

**Purpose:** Own staff target definitions, incentive eligibility, commission computation, bonus decisions and operational performance feedback; Sales remains the transaction source and Reports owns broad analytics.  
**Display items:** Staff target progress, incentive rules, attributable activity, earned/pending commission, bonuses, reversals and review queue.  
**Submodule visibility key:** `employees.incentives_performance` (**Proposed**; hide all related entry points at `0`; validate access again at invocation).  

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Incentive rules, commission calculation & once-only payroll handoff | Intention: Calculate earned sales commissions from qualifying net sales and hand off approved awards to payroll. Covers configuring branch commission rules, computing commissions from completed net sales, and transferring approved unpaid incentives into draft payroll once. | `employees.incentives_performance.commission_calculation` | Employees / Incentives & Performance | Employees; Sales & Billing; Salary & Payroll; Cash Handling | Sales-owned transaction facts + rule + exclusions → auditable earned commission. | Proposed |
| Sales Attribution Review | Intention: Associate eligible completed Sales-owned transactions with the recorded staff actor, without rewriting invoices Covers: Local Sales/Orders immutable actor references → current-branch eligible attribution. | `employees.incentives_performance.sales_attribution_review` | Employees / Incentives & Performance | Employees; Sales & Billing; Orders & Tables | Local Sales/Orders immutable actor references → current-branch eligible attribution. | Proposed |
| Staff target assignment, achievement tracking & branch performance scorecard | Intention: Measure individual employee target progress and operational reliability within the active branch. Covers assigning period targets, tracking credited sales achievement, and presenting a branch-local performance scorecard combining sales attribution and attendance reliability. | `employees.incentives_performance.target_achievement` | Employees / Incentives & Performance | Employees; Sales & Billing; Dashboard; Reports & Analytics | Eligible Sales facts + assigned target → current-period achievement. | Proposed |
| Discretionary bonus nomination/approval, penalty review & incentive dispute resolution | Intention: Govern manager-nominated bonuses, policy-reviewed deductions, and commission attribution disputes. Covers nominating and approving discretionary bonuses, requiring explicit review before any negative adjustment, and resolving staff commission disputes with audit trail. | `employees.incentives_performance.bonus_approval` | Employees / Incentives & Performance | Employees; Salary & Payroll; Administration / Access & Security; Sales & Billing | Pending award + authorized actor → approved payroll-eligible incentive. | Proposed |
| Refund / Return Reconciliation | Intention: Reverse or recalculate impacted commission based on Returns & Refunds-owned approved transaction outcomes Covers: Sales reference + finalized return/refund → delta to earned commission without duplicate refund processing. | `employees.incentives_performance.return_commission_adjustment` | Employees / Incentives & Performance | Employees; Returns & Refunds; Sales & Billing | Sales reference + finalized return/refund → delta to earned commission without duplicate refund processing. | Proposed |

### 7. Staff Documents & History

**Purpose:** Keep employee-specific evidence, lifecycle history, HR documents and exit clearance with restricted access; do not replace Administration's security audit or Branches' assignment ownership.  
**Display items:** Document index, protected attachments, expiry reminders, salary revision trail, employment event history, warnings, offboarding and final settlement status.  
**Submodule visibility key:** `employees.documents_history` (**Proposed**; hide all related entry points at `0`; validate access again at invocation).  

| UI / Function Name | Function Description | Canonical Feature Key | Function Owner | Used / Displayed In | Dependency / Data Flow | Status |
|---|---|---|---|---|---|---|
| Protected HR document index, ID/contract attachments, expiry reminders & retention | Intention: Safeguard confidential employee identity proofs, contracts, and document lifecycle under strict access controls. Covers listing role-permitted documents, attaching protected IDs/contracts, surfacing expiry reminders, and enforcing export/retention/redaction rules. | `employees.documents_history.document_index` | Employees / Staff Documents & History | Employees; Administration / Access & Security; Staff Directory; Dashboard; Administration / Data Management | Current-branch employee + local protected document metadata → filtered index. | Proposed |
| Employment lifecycle timeline, salary revision trail, warnings & HR audit view | Intention: Maintain a complete chronological record of an employee's tenure and compensation revisions in the active branch. Covers viewing joining/confirmation/leave/exit events, effective-dated salary revisions, manager-approved disciplinary notices, and HR change audit logs. | `employees.documents_history.employment_timeline` | Employees / Staff Documents & History | Employees; Salary & Payroll; Branches; Administration; Administration / Access & Security | Employee lifecycle events + owner-module references → chronological view. | Proposed |
| Offboarding Checklist | Intention: Track handover, access-revocation request, assets return and pending salary/advance items as owner-module links Covers: Exit case → owner-module completion acknowledgements → clearance status. | `employees.documents_history.offboarding_checklist` | Employees / Staff Documents & History | Employees; Administration; Assets & Maintenance; Cash Handling | Exit case → owner-module completion acknowledgements → clearance status. | Proposed |
| Exit Clearance Status | Intention: Show unresolved shift, asset, access, salary and advance obligations without directly editing their owning modules Covers: Linked owner states → current-branch clearance summary. | `employees.documents_history.exit_clearance_status` | Employees / Staff Documents & History | Employees; Administration; Assets & Maintenance; Payroll | Linked owner states → current-branch clearance summary. | Proposed |
| Full and Final Settlement Calculation | Intention: Calculate remaining wages, approved incentives, leave payout and recoveries, then request Cash-owned settlement posting Covers: Approved exit date + finalized pay inputs + outstanding advance → final payable draft. | `employees.documents_history.full_final_settlement` | Employees / Staff Documents & History | Employees; Cash Handling; Expenses; Credit & Dues (Future Integration) | Approved exit date + finalized pay inputs + outstanding advance → final payable draft. | Future |
## C. Cross-Module Dependency Matrix

**Count:** 28 explicit canonical-key interaction rows below. These are **dependency relationships**, not newly implemented methods. An external canonical key is reused literally and never recreated as an Employee-owned alias. Other owner modules' not-yet-verified feature keys are reference contracts pending registry reconciliation.

| Canonical Function Key | Function Owner | Consumers | Expected Interaction |
|---|---|---|---|
| `employees.overview.branch_staff_count` | Employees / Overview | Branches / Overview; Dashboard; Administration | Current-branch unique staff count, with active assignment rules; no cross-branch aggregate. |
| `employees.overview.staffing_availability` | Employees / Overview | Branches / Branch Performance; Orders & Tables; Dashboard | Read local duty/leave/attendance readiness without seeing other branches. |
| `employees.overview.present_absent_today` | Employees / Overview | Dashboard; Reports & Analytics | Reuse same attendance classification, not independent dashboard arithmetic. |
| `employees.overview.payroll_readiness` | Employees / Overview | Cash Handling; Expenses | Read status only; Cash posts money and Expenses owns accounting. |
| `employees.staff_directory.employee_profile_view` | Employees / Staff Directory | Branches / Staff Allocation; Administration; Orders & Tables | Link to protected employee profile; old Staff Management alias requires reconciliation. |
| `employees.staff_directory.employee_profile_create` | Employees / Staff Directory | Administration / Data Management; Branches | Create only an employee business profile; role/login and branch assignment remain external. |
| `admin.data_management.confirm_local_import` | Administration / Data Management | Employees / Staff Directory; Customers; Suppliers; Inventory | Reuse implemented generic Employees/Staff batch importer and its local transaction/permissions. |
| `admin.data_management.validate_import` | Administration / Data Management | Employees / Staff Directory | Reuse existing generic Excel/CSV inspection; employee-specific validity is Employee-owned. |
| `admin.data_management.verify_import_access` | Administration / Data Management | Employees / Staff Directory | Reuse approved import quota; this is not automatically a complete staff-seat entitlement policy. |
| `admin.access_security.role_permission_matrix` | Administration / Access & Security | Employees; Branches; all business modules | Read four role labels and effective function rights, never grant access from Employee UI. |
| `admin.access_security.access_denied_feedback` | Administration / Access & Security | Employees; all business modules | Use one permission/upgrade rejection path on hidden or direct function calls. |
| `branches.staff_allocation.current_roster` | Branches / Staff Allocation | Employees / Staff Directory; Administration | Consume active-branch assignment roster only; no remote branch directory. |
| `branches.staff_allocation.temporary_transfer_request` | Branches / Staff Allocation | Employees / Staff Directory; Administration (Future Integration) | Future centrally approved exceptional transfer, with no foreign staff operations. |
| `employees.attendance_shifts.clock_in` | Employees / Attendance & Shifts | Salary & Payroll; Orders & Tables; Reports & Analytics | Own attendance start; cannot be Cash Handling cashier-shift open. Own work-time end; cash drawer close is distinct. |
| `employees.attendance_shifts.attendance_period_summary` | Employees / Attendance & Shifts | Salary & Payroll; Reports & Analytics | Supply approved worked hours/days to calculator and detailed reporting. |
| `employees.leave_management.leave_approval` | Employees / Leave Management | Attendance & Shifts; Salary & Payroll; Expenses | Approved leave modifies payable/absence inputs, not a financial transaction. Send unpaid units to payroll; Expense owner receives finalized recognized obligation only. |
| `employees.salary_payroll.payroll_draft_preview` | Employees / Salary & Payroll | Cash Handling; Expenses; Reports & Analytics | Calculate proposed salary components locally, before posting or expense recognition. |
| `employees.salary_payroll.payroll_finalize_lock` | Employees / Salary & Payroll | Cash Handling; Expenses; Reports & Analytics | Create authoritative finalized payroll obligation once; consumers reference it. |
| `employees.salary_payroll.salary_advance_request` | Employees / Salary & Payroll | Cash Handling; Credit & Dues (Future Integration); Reports & Analytics | Own staff advance approval, not physical disbursement or customer/supplier dues. Reconcile advance payout evidence and payroll recoveries without duplicate cash ledger. |
| `employees.salary_payroll.payroll_payment_status` | Employees / Salary & Payroll | Cash Handling; Expenses; Reports & Analytics | Read owner-posted payment and expense references for payroll settlement state. |
| `employees.incentives_performance.sales_attribution_review` | Employees / Incentives & Performance | Sales & Billing; Orders & Tables | Consume completed Sales/Orders actor references; never mutate source sales. |
| `employees.incentives_performance.commission_calculation` | Employees / Incentives & Performance | Salary & Payroll; Reports & Analytics; Cash Handling | Calculate earned incentives from approved Sales outcomes and local rules. Approved incentives enter one payroll period, without a separate disbursement. |
| `employees.incentives_performance.return_commission_adjustment` | Employees / Incentives & Performance | Returns & Refunds; Salary & Payroll | Use return/refund status from its owner and correct commission exactly once. |
| `employees.documents_history.offboarding_checklist` | Employees / Staff Documents & History | Administration; Branches; Assets & Maintenance; Cash Handling | Track each owning module's clearance acknowledgement, not duplicate action. |
| `employees.documents_history.full_final_settlement` | Employees / Staff Documents & History | Salary & Payroll; Cash Handling; Expenses (Future Integration) | Calculate exit obligation; Cash/Expenses own executed postings. |
| `reports.overview.branch_reports_navigation` | Reports & Analytics / Overview | Employees / Overview; Salary & Payroll | Navigate to future current-branch historical analytics; no all-branch data. |
| `admin.backup_sync.business_sync_queue` | Administration / Backup & Sync | Employees; all business modules | Consume existing shared sync diagnostics/queue, no new employee sync transport. |
| `admin.system_maintenance.feature_catalog_status` | Administration / System & Maintenance | Employees; all business modules | Inspect locally effective feature catalog; no independent Employee feature registry. |

### Ownership boundaries and future integration

- **Administration:** Owns authentication/access/role and plan/device administration, audited security decisions, generic Excel/CSV import and centralized sync/backup diagnostics. Employees owns business profiles, attendance and pay. Reuse the existing `DataImportService` Employees/Staff flow rather than creating a second parser/commit engine. A staff profile is not a login account.
- **Branches:** Owns the current-branch assignment and temporary/permanent transfer requests; Employees owns the worker profile and compensation. The POS remains single-branch; foreign-branch operations are forbidden. **Future Integration:** minimal centrally authorized transfer handoff only.
- **Sales & Billing:** Owns invoices, bill history, staff actor references, payment at checkout and reversals. Employees only evaluates attributable eligible activity/commission; never alters an invoice for payroll.
- **Orders & Tables:** Owns table/order assignments, kitchen and order flow. Employees may expose current-branch on-duty staff selection. **Future Integration:** verified actor attribution for commission.
- **Cash Handling:** Owns drawer/cash shifts and actual salary/advance disbursement, receipt, reconciliation and cash ledger. Attendance shifts are employee work-time records, not drawer shifts. Finalized payroll is not automatically a paid salary.
- **Expenses:** Owns financial classification and recognition of salary-related expense and approved accounting reports; it consumes one Payroll-owned obligation, without recalculating payroll or duplicating payouts.
- **Reports & Analytics:** Owns long-range employee productivity, attendance, payroll cost and target trend reports for the active branch; consumes canonical Employee/Sales/Cash/Expense calculations and never runs cross-branch comparisons in POS.
- **Dashboard:** Owns quick, permission-aware headline UI. Staff counts and availability are computed by Employee owner and displayed by Dashboard with sensitive fields masked.
- **Returns & Refunds:** Owns actual return/refund outcome; Employees calculates only commission delta after an authorized status change.
- **Assets & Maintenance:** Owns equipment assignment/return and condition; Employee offboarding refers to asset-clearance status, not asset-ledger writes.
- **Customers, Suppliers, Purchase, Inventory & Stock:** Remain owners of customer/supplier masters, procurement and stock. Staff actor fields may be attributed; Employee cannot modify those domains. **Future Integration:** optional staff assignment/approval references after domain approval.
- **Credit & Dues:** Customer/supplier due creation, collection, adjustment and settlement are Credit-owned and must not be mistaken for staff salary advances. **Future Integration:** explicitly approved separation and shared settlement evidence, contingent on module/catalog resolution.
- **System Sync / Activation:** Existing activated local branch binding, app module/feature catalog, authorized roster and plan snapshots are shared platform controls. Never create another Employee-local sync worker or let hosting perform live payroll operations.

## D. Functional and Security Acceptance Criteria

1. Employee module entry is absent when local `app_modules` effective `employees` value is `0`. Under value `1`, submodule and function toggles still require effective local user/plan permission.
2. Every proposed Employee function with a resolved `0` must be unavailable from tabs, contextual menus, quick actions, counts/charts, keyboard shortcuts, exports, routes and direct service calls. Denial cannot reveal employee or pay data.
3. UI presents seven approved-order tabs when enabled; Overview is pinned first, never drag-reordered, and tab swipe/selection stays aligned with the existing shared navigation widget.
4. A device bound to Branch A must return **zero** Branch B employees, salary, attendance, leave, incentives or documents in any UI, calculation, export, sync payload or API-backed view.
5. Creating or importing an employee never creates an elevated user role, grants login, changes device entitlement or assigns a different branch without the dedicated owner policy.
6. Directory edits preserve immutable original business history and audit changes; deactivating staff does not delete old invoices, attendance, payslips or expense references.
7. Local attendance punches, corrections, leave requests, payroll drafts and approval events are durable offline, are safely deduplicated across retries and use the existing authorized sync engine.
8. Attendance work shifts, cashier cash shifts, roster branch assignments and order staff assignments are separate identifiable workflows; a status change in one does not silently mutate another.
9. Leave/absence/overtime affects only eligible, approved payroll inputs; pending or denied changes never silently alter locked salary results.
10. Finalized payroll and approved salary advances are not “paid” until Cash-owned disbursement has been recorded; Expenses owner recognizes each applicable obligation once, using stable references.
11. Returns and voids adjust eligible commissions at most once and preserve the sale/refund owner record; no duplicate Sales, Returns or Credit transaction is generated.
12. Only authorized personnel can view pay, ID proofs, detailed attendance adjustments, warnings or payslips. Employee self-service, when approved, is restricted to the current authenticated employee.
13. Any unknown/stale required authoritative plan, role, branch or feature snapshot fails securely without a live hosting-side business calculation; permitted ordinary offline operations continue using valid cached policy.
14. All Employee proposed functionality is explicitly **not implemented** until approved and verified; importing an Employees/Staff workbook through Administration does not satisfy Directory, Leave, Payroll or Attendance acceptance.
15. New schema, database migrations, API contracts, feature catalogs, folders, Dart code and cross-repository edits are outside this documentation-only approval.

## E. Open Decisions / Conflicts / Needs Verification

| ID | Topic | Unresolved requirement or conflict |
|---|---|---|
| NV-01 | Feature catalog seeding | The `employees.*` seven submodule and function keys are not demonstrated as present in branch-scoped `app_features`. No catalog/config write is approved; names remain proposed. |
| NV-02 | Employee profile alias in Branches document | Existing Branches draft references `employees.staff_directory.employee_profile_view`; this seven-submodule design proposes `employees.staff_directory.employee_profile_view`. They are the **same** function and must be reconciled to one canonical key before implementation. Do not seed both. |
| NV-03 | Administration namespace conflict | Administration document proposes `admin.*` while Branches draft uses `administration.*` for some same-owner functions; actual module ID is `administration`. Preserve verified existing Admin reference where available and resolve one approved canonical registry namespace later; do not duplicate keys. |
| NV-04 | Seven-submodule approval status | The seven named tabs came from the latest Employee proposal. No separate explicit approval of the tab taxonomy or Employee implementation was found. Documentation authorization does not approve implementation. |
| NV-05 | Staff cap and device cap | Plan-specific staff limits and authoritative staff-slot validation function/owner have not been verified. Device counts are not staff entitlements. |
| NV-06 | Staff import identity alignment | Existing Administration importer has Employees/Staff import types and local-only profiles, while system roster has centrally synchronized users. Final employee-code/staff-code mapping, identity reconciliation and login promotion are unresolved. |
| NV-07 | Payroll policy | Frequency, attendance rounding, paid/unpaid leave, statutory deductions, overtime, tax, incentives, off-cycle adjustment and final settlement formulas require explicit local-business and legal-policy approval. |
| NV-08 | Advance and payment handoff | The precise Employee advance obligation vs Cash disbursement vs Expenses accounting vs Credit scope, reversals and partial settlement evidence remain to be approved. |
| NV-09 | HR privacy | Document encryption/media handling, identity-proof access, retention, sensitive salary permissions, self-service authentication and secure sharing need approved privacy controls. |
| NV-10 | Attendance authentication | Optional QR/PIN attendance requires identity validation, anti-replay, shared-device misuse controls and policy; no biometric enrolment or raw biometric storage is approved. |
| NV-11 | Leave and working-time policy | Holiday calendars, tenure accrual, break pay rules, late grace, missed punches, overtime approvals and overnight shift calculations are not defined in inspected authoritative policy. |
| NV-12 | Performance attribution | Sales/Orders actor attribution, refunds/voids, shared-sales commissions and approved incentive period rules require verified event ownership before calculation. |
| NV-13 | Cross-branch assignment transfer | Branches owns assignment and future transfer requests; the POS may not access foreign staff or operations. Exceptional handoff protocol and approval are unresolved. |
| NV-14 | Credit & Dues catalog | Hosted discussions mention a Credit feature group, but target `v1.0.1` has no direct `credit/` module folder. Do not add it; settle future integration with an approved module key and architecture. |
| NV-15 | Full conversation coverage | Full direct transcripts and accepted feature-key catalogs for all other module discussions are not available in the inspected repository. Cross-check available Administration/Branches documents, local sources and project discussion summaries; treat external unverified keys as provisional. |
| NV-16 | Runtime and end-to-end testing | This is a documentation-only change. Employee screens do not exist; no Flutter Android/Windows, payroll or employee permission test can be claimed as passed for these proposed functions. |

**Resolution rule:** Never resolve a conflict by inventing a second feature key, a second business ledger, a parallel user registry or an additional folder. Verify current owner/feature catalog, propose the exact affected files and obtain separate approval before implementation.

## F. Source References

### Repository files verified read-only on `v1.0.1`

- [`.ai/AGENT_RULES.md`](../../../.ai/AGENT_RULES.md) — repository, branch, no-new-folder, reuse-first and explicit approval policy.
- [`.ai/PROJECT_CONTEXT.md`](../../../.ai/PROJECT_CONTEXT.md) — chronology of local-first POS, activated branch binding, sync/capability development and approved repository boundaries; legacy notes are not automatically implemented in this repository.
- [`lib/features/employees/.gitkeep`](.gitkeep) — only existing file in Employee module folder at documentation review.
- [`Employees.json`](../../core/database/Data%20Inject/Modules/Employees.json) — existing `employees` module identifier/title/group/default metadata.
- [`app_data_provider.dart`](../../core/common/app_data_provider.dart) — reads activated local modules, features, plan snapshots and branch roster.
- [`app_database.dart`](../../core/database/app_database.dart) — current local roster, module and feature readers, SQLCipher and system policy/sync integration.
- [`database_tables.dart`](../../core/database/database_tables.dart) — inspected **only to verify existing naming/identity conventions**; no schema design proposed here.
- [`data_import_service.dart`](../administration/data_import_service.dart) — implemented Administration Employees/Staff import and local authorization/transaction flow.
- [`UiSubModuleNavigation`](../../ui_kit/sub_module_navigation.dart) — shared fixed-Overview navigation, active-tab scrolling and inactivity visibility behavior.
- [`system_sync.dart`](../../core/system_sync/system_sync.dart) — verified existing hourly system config/roster/license synchronization implementation in the POS; deployment of external dependencies not independently verified.
- [`Administration Functional Expectation.md`](../administration/Functional%20Expectation.md) — Admin-owned import, permissions, licensing and backup/sync boundaries; proposes `admin.*` keys.
- [`Branches Functional Expectation.md`](../branches/Functional%20Expectation.md) — branch assignment, current-branch isolation, transfer boundaries, and **provisional** Employee profile function alias.

### Related project discussions (available conversational context; exact direct links not verified)

- **2026-11-21 — Employee Module Development (current discussion):** seven-tab proposal, scope split from Administration, Cash Handling, Expenses, Sales, and future self-service/QR/bulk import.
- **2026-11-21 — Sub Module Template:** shared Overview-first fixed position, auto-hidden tabs after five seconds, reveal-on-interaction and active tab visibility.
- **2026-11-19–21 — System Sync Architecture Design:** branch-scoped locally cached module/feature configuration, centrally synced roster, offline-first queue and single-branch identity.
- **2026-11-21 — Dashboard Module Overview:** POS must never display other branches' employee or financial records; future organization-wide application is separate.
- **2026-11-21 — Administration and Branches Module discussions:** access policy, onboarding/import, staff allocation, owner boundary and strict active branch.
- **2026-11-21 — Sales & Billing, Orders & Tables, Cash Handling, Expenses, Returns & Refunds, Reports & Analytics, Credit & Dues, Suppliers, Customers, Inventory & Stock, Purchase, Assets & Maintenance:** relevant domain boundaries and deferred integrations; complete verbatim transcripts and canonical feature catalogs were **not** available from the inspected GitHub source (**Needs Verification**).
- **2026-10-22–31 — Prior Employee Management / role and branch planning:** historical multi-section Employee blueprint, four-role constraints and offline-first design; earlier module subdivisions are superseded for **this proposal** by the latest seven-tab wording but not treated as implementation approval.

## G. Documentation-Only Change Boundary and Coverage

**Only permitted repository change:** create this `lib/features/employees/Functional Expectation.md` within the already-existing `employees/` folder. No new directories, no code/database/API/schema/catalog/configuration edits, no other repository or branch modifications.

**Coverage:** 7 proposed Employee submodules; 35 functional-table entries (34 Employee-owned proposed/future functions; 1 implemented cross-owned reference); 28 cross-module matrix entries; 16 explicit unresolved/verification items.

**Verification scope:** Read-only review of the file paths referenced above, document consistency/key-prefix checks and isolated GitHub contents-file creation. No Flutter analyzer, runtime build, Android/Windows test, external admin/API change or functional acceptance test is implied.
