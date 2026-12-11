import 'dart:convert';

import 'package:app_kallah_pos/core/common/module_foundation/module_foundation.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/features/customers/customers_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, Database raw, int branchId})> _seedCustomersFixture({
  List<String>? disabledKeys,
  int actorUserId = 1,
}) async {
  sqfliteFfiInit();
  final db = AppDatabase(
    databaseFactory: databaseFactoryFfiNoIsolate,
    databasePath: inMemoryDatabasePath,
    databaseKey: base64UrlEncode(List.generate(32, (i) => i + 1)),
    tenantUid: 'T1',
    branchUid: 'B1',
    deviceId: 41,
    userId: actorUserId,
  );
  addTearDown(db.close);
  await db.upsertHostedBranch(
    hostedTenantUid: 'T1',
    hostedBranchUid: 'B1',
    hostedBranchCode: 'B01',
    hostedBranchName: 'Lingam Nagar',
    hostedBusinessType: 'bakery',
  );
  await db.applySystemRoster(
    devices: [
      {
        'device_id': 41,
        'label': 'Emulator',
        'platform': 'android',
        'status': 'active',
        'assigned_user_id': actorUserId,
      },
    ],
    users: const [
      {
        'user_id': 1,
        'display_name': 'Mani Owner',
        'role_code': 'owner',
        'status': 'active',
      },
      {
        'user_id': 2,
        'display_name': 'Karthik Cashier',
        'role_code': 'employee',
        'status': 'active',
      },
    ],
  );
  final disabled = disabledKeys?.toSet() ?? const <String>{};
  await db.applySystemCatalog(
    modules: const [
      {'module_key': 'customers', 'enabled': true},
      {'module_key': 'credit', 'enabled': true},
    ],
    features: [
      for (final f in CustomersFunctionKeys.all)
        {
          'module_key': 'customers',
          'feature_key': f,
          'enabled': !disabled.contains(f),
        },
      {
        'module_key': 'credit',
        'feature_key': 'credit.accounts.customer_outstanding',
        'enabled': true,
      },
    ],
    assetModules: const [],
  );
  final raw = await db.open();
  final branchId = ModuleFoundation.number(
    (await raw.query('org_branches', limit: 1)).single['branch_id'],
  );
  return (db: db, raw: raw, branchId: branchId);
}

void main() {
  test('Customers full lifecycle covers all 7 submodules & 27 keys', () async {
    final fx = await _seedCustomersFixture();
    final cust = CustomersService(fx.db);

    // 1. Directory: Add primary + duplicate customer, save preferences, tax ID, address
    final id1 = await cust.saveCustomer(
      name: 'Priya Sharma',
      phone: '9876543210',
      taxNumber: '33ABCDE1234F1Z5',
      address: '14 Lingam Nagar Main Rd',
      newPartyUid: 'CUST-PRIYA',
    );
    await cust.saveCustomer(
      name: 'Priya S (Dup)',
      phone: '9876543211',
      newPartyUid: 'CUST-DUP',
    );
    await cust.saveCustomerPreferences(
      partyUid: 'CUST-PRIYA',
      preferences: 'Eggless cakes, WhatsApp receipts',
    );

    // Seed 2 posted sales for Priya to verify visit frequency & 100% repeat customer rate
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 1; i <= 2; i++) {
      await fx.raw.insert('pos_sales', {
        'sale_uid': 'S-PRIYA-$i',
        'branch_id': fx.branchId,
        'customer_id': id1,
        'sale_no': 'INV-00$i',
        'status': 'POSTED',
        'sub_total_paise': 50000,
        'tax_paise': 0,
        'discount_paise': 0,
        'total_paise': 50000,
        'created_at_ms': now,
        'posted_at_ms': now,
        'last_updated': now,
      });
    }

    // 2. Groups: Create VIP + Wholesale groups & assign customer
    await cust.saveGroup(groupName: 'VIP Bakery Club', groupType: 'VIP');
    await cust.saveGroup(groupName: 'Catering Wholesale', groupType: 'WHOLESALE');
    var snap = await cust.load();
    final vipGroup = snap.groups.firstWhere((g) => g['group_kind'] == 'VIP');
    await cust.assignCustomerToGroup(
      groupUid: '${vipGroup['record_uid']}',
      partyUid: 'CUST-PRIYA',
    );
    // Duplicate group membership blocked
    await expectLater(
      cust.assignCustomerToGroup(
        groupUid: '${vipGroup['record_uid']}',
        partyUid: 'CUST-PRIYA',
      ),
      throwsStateError,
    );

    // 3. Loyalty: Rule config, Earn on sale, Reverse on return, Manager adjustment & Offer Eligibility
    await cust.saveLoyaltyRule(
      pointsPerHundredRupees: 2,
      description: '2 pts per ₹100 eligible sale',
    );
    final earnUid = await cust.earnPointsOnSale(
      partyUid: 'CUST-PRIYA',
      saleReference: 'INV-001',
      saleAmountPaise: 150000, // ₹1,500 * 2 = 30 pts
      pointsPerHundredRupees: 2,
    );
    await cust.postRewardPoints(
      partyUid: 'CUST-PRIYA',
      pointsDelta: 10,
      reason: 'Birthday bonus',
    );
    snap = await cust.load();
    expect(snap.loyaltyPointsByParty['CUST-PRIYA'], 40);
    expect(snap.offerEligibilityLabel('CUST-PRIYA'), contains('VIP'));

    await cust.reverseRewardEntry(
      originalEntryUid: earnUid,
      reason: 'Invoice INV-001 returned',
    );
    // Double reversal must fail
    await expectLater(
      cust.reverseRewardEntry(
        originalEntryUid: earnUid,
        reason: 'Duplicate reversal',
      ),
      throwsStateError,
    );
    snap = await cust.load();
    expect(snap.loyaltyPointsByParty['CUST-PRIYA'], 10);

    // 4. Engagement: Communication consent + Greeting template + WhatsApp share log
    await cust.recordConsent(
      partyUid: 'CUST-PRIYA',
      channel: 'WHATSAPP',
      granted: true,
      note: 'Opted in at billing',
    );
    await cust.saveGreetingTemplate(
      title: 'Birthday Cake Offer',
      messageBody: 'Happy Birthday! Enjoy 10% off today.',
    );
    await cust.logInteraction(
      partyUid: 'CUST-PRIYA',
      kind: 'WHATSAPP',
      summary: 'Shared Birthday Cake Offer',
    );

    // 5. Feedback & Insights: Rating + Complaint -> Resolve
    await cust.logInteraction(
      partyUid: 'CUST-PRIYA',
      kind: 'FEEDBACK',
      summary: 'Loved the chocolate truffle cake',
      rating: 5,
    );
    final cmpUid = await cust.createComplaint(
      partyUid: 'CUST-PRIYA',
      subject: 'Box corner bent',
      details: 'Outer carton dented',
      severity: 'LOW',
    );
    snap = await cust.load();
    expect(snap.openComplaintsCount, 1);
    expect(snap.averageRating, 5.0);
    expect(snap.visitCountByParty['CUST-PRIYA'], 2);
    expect(snap.repeatCustomerRatePct, 100.0);

    await cust.resolveComplaint(
      complaintUid: cmpUid,
      resolutionNote: 'Replaced cake box with complimentary pastry',
    );

    // 6. Reviewed Duplicate Profile Merge (moves duplicate data & archives duplicate)
    await cust.mergeCustomerProfiles(
      primaryPartyUid: 'CUST-PRIYA',
      duplicatePartyUid: 'CUST-DUP',
      reason: 'Merged duplicate profile',
    );

    snap = await cust.load();
    expect(snap.customerCount, 1);
    expect(snap.newCustomerCount, 1);
    expect(snap.openComplaintsCount, 0);
    expect(snap.consentByParty['CUST-PRIYA'], 'GRANTED');
    expect(snap.preferencesByParty['CUST-PRIYA'], contains('Eggless'));
    expect(snap.templates.length, 1);
    expect(snap.creditAvailable, isTrue);

    expect(await fx.raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('Customers enforces search-only redaction & fail-closed feature gating', () async {
    final fx = await _seedCustomersFixture(
      disabledKeys: [
        CustomersFunctionKeys.customerProfileView,
        CustomersFunctionKeys.retailAndWholesaleClassification,
        CustomersFunctionKeys.recordCommunicationConsent,
        CustomersFunctionKeys.createComplaint,
      ],
    );
    final cust = CustomersService(fx.db);
    await cust.saveCustomer(
      name: 'Ravi Kumar',
      phone: '9988776655',
      taxNumber: '33ZZZZZ9999Z1Z5',
      address: 'Secret Home Address',
      newPartyUid: 'CUST-RAVI',
    );

    // Search-only access MUST strip tax_number and address_json!
    final snap = await cust.load();
    expect(snap.customers.single['party_name'], 'Ravi Kumar');
    expect(snap.customers.single.containsKey('tax_number'), isFalse);
    expect(snap.customers.single.containsKey('address_json'), isFalse);

    // Disabled keys must throw StateError even for Owner
    await expectLater(
      cust.saveGroup(groupName: 'Bulk Buyers', groupType: 'WHOLESALE'),
      throwsStateError,
    );
    await expectLater(
      cust.recordConsent(
        partyUid: 'CUST-RAVI',
        channel: 'WHATSAPP',
        granted: true,
        note: 'Blocked',
      ),
      throwsStateError,
    );
    await expectLater(
      cust.createComplaint(
        partyUid: 'CUST-RAVI',
        subject: 'Blocked',
        details: 'Blocked',
      ),
      throwsStateError,
    );
  });

  test('Employee role cannot execute supervisor-only merge, rules, or point corrections', () async {
    final fx = await _seedCustomersFixture(actorUserId: 2);
    final cust = CustomersService(fx.db);

    await cust.saveCustomer(name: 'Asha', phone: '9111122222', newPartyUid: 'C1');
    await cust.saveCustomer(name: 'Asha2', phone: '9111122223', newPartyUid: 'C2');

    await expectLater(
      cust.mergeCustomerProfiles(
        primaryPartyUid: 'C1',
        duplicatePartyUid: 'C2',
        reason: 'Not supervisor',
      ),
      throwsStateError,
    );
    await expectLater(
      cust.saveLoyaltyRule(pointsPerHundredRupees: 5, description: 'Not supervisor'),
      throwsStateError,
    );
    await expectLater(
      cust.postRewardPoints(partyUid: 'C1', pointsDelta: 50, reason: 'Not supervisor'),
      throwsStateError,
    );
  });
}
