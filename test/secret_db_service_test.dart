import 'dart:convert';
import 'dart:io';

import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:app_kallah_pos/Secret Page/secret_db_dashboard_tab.dart';
import 'package:app_kallah_pos/Secret Page/secret_db_tables_tab.dart';
import 'package:app_kallah_pos/Secret Page/secret_db_editor_tab.dart';
import 'package:app_kallah_pos/Secret Page/secret_db_export_service.dart';
import 'package:app_kallah_pos/Secret Page/secret_db_service.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

void main() {
  test('Secret Console reuses SQLCipher, audits master CRUD, soft-deletes and exports',
      () async {
    sqfliteFfiInit();
    final folder = await Directory.systemTemp.createTemp('kallah_secret_test_');
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(folder.path, 'kallah.db'),
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      deviceId: 151,
      tenantUid: 'secret-test-tenant',
      branchUid: 'secret-test-branch',
    );
    var active = true;
    final service = SecretDbService(db, isActive: () => active);

    try {
      final tables = await service.tableNames();
      expect(tables.length, greaterThanOrEqualTo(25));
      expect(tables, contains('mst_units'));
      expect(tables, contains('sys_audit_events'));

      final summary = await service.summary();
      expect(summary.length, tables.length);

      expect((await service.table('sys_audit_events')).canEdit, isFalse);
      expect((await service.table('mst_units')).canEdit, isTrue);

      final id = await service.insert('mst_units', {
        'unit_uid': 'test-secret-uid',
        'unit_code': 'BX',
        'unit_name': 'Box',
      });
      expect(id, greaterThan(0));

      // PRAGMA-driven foreign-key picker finds the real referenced table,
      // shows its integer ID alongside the human-readable unit name.
      final itemInfo = await service.table('mst_items');
      final unitRef = itemInfo.foreignKeyFor('unit_id');
      expect(unitRef, isNotNull);
      expect(unitRef!.table, 'mst_units');
      expect(unitRef.referencedColumn, 'unit_id');
      final choices = await service.referenceOptions(
        itemInfo,
        unitRef,
        selectedId: id,
      );
      expect(choices.any((option) =>
          option.id == id && option.label == 'Box'), isTrue);

      var rows = await service.browse('mst_units', search: 'Box');
      expect(rows.rows.length, 1);
      final original = rows.rows.single;
      expect(original['sync_status'], 'NOT_SYNCED');

      expect(await service.update('mst_units', original, {
        'unit_name': 'Carton',
      }), 1);
      rows = await service.browse('mst_units', search: 'Carton');
      expect(rows.rows.length, 1);
      expect(rows.rows.single['row_version'], greaterThan(original['row_version'] as int));

      expectLater(
        service.update('mst_units', original, {'unit_name': 'Stale'}),
        throwsA(isA<StateError>()),
      );
      expect(await service.delete('mst_units', rows.rows.single), 1);
      final allRows = await service.browse('mst_units');
      expect(allRows.rows.single['deleted_at_ms'], isNotNull);
      expect(allRows.rows.single['sync_status'], 'NOT_SYNCED');

      final audit = await service.browse('sys_audit_events');
      expect(audit.rows.length, 3);
      expectLater(
        service.insert('sys_audit_events', {'action': 'BYPASS'}),
        throwsA(isA<StateError>()),
      );

      final exporter = SecretDbExportService(service);
      final csv = await exporter.selectedCsv('mst_units', folder);
      expect(await csv.readAsString(), contains('Carton'));
      final zip = await exporter.allTablesZip(folder);
      final raw = await zip.readAsBytes();
      expect(raw.take(4), [0x50, 0x4B, 0x03, 0x04]);

      active = false;
      await expectLater(service.tableNames(), throwsA(isA<StateError>()));
      await expectLater(
        service.insert('mst_units', {'unit_uid': 'blocked'}),
        throwsA(isA<StateError>()),
      );
    } finally {
      await db.close();
      await folder.delete(recursive: true);
    }
  });

  testWidgets('Secret Console auto-closes at 30 seconds idle and returns Home',
      (tester) async {
    sqfliteFfiInit();
    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('kallah_secret_idle_')))!;
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(folder.path, 'idle.db'),
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      deviceId: 151,
      tenantUid: 'secret-test-tenant',
      branchUid: 'secret-test-branch',
    );
    var active = true;
    var exits = 0;
    var clock = DateTime(2026, 11, 19);
    final service = SecretDbService(db, isActive: () => active);
    await tester.runAsync(db.open);
    await tester.pumpWidget(MaterialApp(home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () {
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => SecretDbConsole(
                service: service,
                now: () => clock,
                onExit: () { active = false; exits++; },
              ),
            ));
          },
          child: const Text('Home'),
        ),
      ),
    )));
    await tester.tap(find.text('Home'));
    await _settleIo(tester);
    expect(find.byKey(const ValueKey('secret-page')), findsOneWidget);
    clock = clock.add(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(exits, 1);
    expect(find.text('Home'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(db.close);
    await tester.runAsync(() => folder.delete(recursive: true));
  });

  testWidgets('SQLite records render as a two-axis scrollable table with Edit first',
      (tester) async {
    sqfliteFfiInit();
    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('kallah_secret_grid_')))!;
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(folder.path, 'grid.db'),
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      deviceId: 151,
      tenantUid: 'secret-test-tenant',
      branchUid: 'secret-test-branch',
    );
    final service = SecretDbService(db, isActive: () => true);
    try {
      await tester.runAsync(db.open);
      await tester.runAsync(() => service.insert('mst_units', {
        'unit_uid': 'grid-unit-uid',
        'unit_code': 'BX',
        'unit_name': 'Box',
      }));
      Map<String, Object?>? clickedRow;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SecretDbTablesTab(
          service: service,
          selectedTable: 'mst_units',
          onTableChanged: (_) {},
          onEdit: (_, row) => clickedRow = row,
        )),
      ));
      await _settleIo(tester);
      expect(find.byKey(const ValueKey('secret-sqlite-data-grid')), findsOneWidget);
      expect(find.byKey(const ValueKey('secret-grid-horizontal')), findsOneWidget);
      expect(find.byKey(const ValueKey('secret-grid-vertical')), findsOneWidget);
      expect(find.byKey(const ValueKey('secret-table-record-list')), findsNothing);
      final grid = tester.widget<DataTable>(
        find.byKey(const ValueKey('secret-sqlite-data-grid')),
      );
      expect(grid.columns.length, greaterThan(2));
      expect(grid.rows.length, 1);
      await tester.tap(find.byKey(const ValueKey('secret-edit-row-0')));
      await tester.pump();
      expect(clickedRow?['unit_name'], 'Box');
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      await tester.runAsync(db.close);
      await tester.runAsync(() => folder.delete(recursive: true));
    }
  });

  testWidgets('SQLite grid resizes, auto-fits and reveals the complete cell value',
      (tester) async {
    sqfliteFfiInit();
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() async => tester.binding.setSurfaceSize(null));
    final folder =
        (await tester.runAsync(() => Directory.systemTemp.createTemp('kallah_secret_column_width_')))!;
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(folder.path, 'width.db'),
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      deviceId: 151,
      tenantUid: 'secret-test-tenant',
      branchUid: 'secret-test-branch',
    );
    final service = SecretDbService(db, isActive: () => true);
    const fullName = 'A descriptive unit name that must remain completely '
        'readable after resizing, auto fit, and opening its detail popup.';
    try {
      await tester.runAsync(db.open);
      await tester.runAsync(() => service.insert('mst_units', {
        'unit_uid': 'width-test-unit-uid',
        'unit_code': 'BOX',
        'unit_name': fullName,
      }));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SecretDbTablesTab(
            service: service,
            selectedTable: 'mst_units',
            onTableChanged: (_) {},
            onEdit: (_, __) {},
          ),
        ),
      ));
      await _settleIo(tester);

      final header =
          find.byKey(const ValueKey('secret-column-header-unit_name'));
      final handle =
          find.byKey(const ValueKey('secret-resize-column-unit_name'));
      final autoFit =
          find.byKey(const ValueKey('secret-autofit-column-unit_name'));
      expect(header, findsOneWidget);
      final initialWidth = tester.getSize(header).width;
      await tester.ensureVisible(handle);
      await tester.drag(handle, const Offset(100, 0));
      await tester.pump();
      final resizedWidth = tester.getSize(header).width;
      expect(resizedWidth, greaterThan(initialWidth + 50));

      await tester.ensureVisible(autoFit);
      await tester.tap(autoFit);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(autoFit);
      await _settleIo(tester);
      final fittedWidth = tester.getSize(header).width;
      expect(fittedWidth, greaterThan(resizedWidth));

      final cell = find.byKey(const ValueKey('secret-cell-0-unit_name'));
      await tester.ensureVisible(cell);
      await tester.tap(cell);
      await _settleIo(tester);
      expect(find.byKey(const ValueKey('secret-full-cell-value')),
          findsOneWidget);
      final displayed = tester.widget<SelectableText>(
          find.byKey(const ValueKey('secret-full-cell-value')));
      expect(displayed.data, fullName);
      expect(find.text('Copy'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await _settleIo(tester);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      await tester.runAsync(db.close);
      await tester.runAsync(() => folder.delete(recursive: true));
    }
  });

  testWidgets('Dashboard count opens grid; Editor Cancel returns to same table',
      (tester) async {
    sqfliteFfiInit();
    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('kallah_secret_nav_')))!;
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(folder.path, 'nav.db'),
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      deviceId: 151,
      tenantUid: 'secret-test-tenant',
      branchUid: 'secret-test-branch',
    );
    final service = SecretDbService(db, isActive: () => true);
    try {
      await tester.runAsync(db.open);
      await tester.runAsync(() => service.insert('mst_units', {
        'unit_uid': 'nav-unit-uid',
        'unit_code': 'EA',
        'unit_name': 'Each',
      }));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SecretDbConsole(
          service: service,
          onExit: () {},
        )),
      ));
      await _settleIo(tester);

      final dashboardRow =
          find.byKey(const ValueKey('secret-dashboard-table-mst_units'));
      for (var step = 0; step < 20 && dashboardRow.hitTestable().evaluate().isEmpty; step++) {
        await tester.drag(find.byKey(const ValueKey('secret-dashboard-overview')),
            const Offset(0, -320));
        await _settleIo(tester);
      }
      expect(dashboardRow.hitTestable(), findsOneWidget);
      await tester.tap(dashboardRow);
      await _settleIo(tester);
      expect(find.byKey(const ValueKey('secret-sqlite-data-grid')), findsOneWidget);
      expect(find.text('mst_units'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('secret-edit-row-0')));
      await _settleIo(tester);
      expect(find.text('Record Editor'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('secret-editor-cancel')), 350,
          scrollable: find.descendant(of: find.byType(SecretDbEditorTab),
            matching: find.byType(Scrollable)).first);
      await tester.tap(find.byKey(const ValueKey('secret-editor-cancel')));
      await _settleIo(tester);
      expect(find.byKey(const ValueKey('secret-sqlite-data-grid')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      await tester.runAsync(db.close);
      await tester.runAsync(() => folder.delete(recursive: true));
    }
  });

  testWidgets('Declared foreign key opens searchable ID plus name selector',
      (tester) async {
    sqfliteFfiInit();
    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('kallah_secret_fk_')))!;
    final db = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(folder.path, 'fk.db'),
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      deviceId: 151,
      tenantUid: 'secret-test-tenant',
      branchUid: 'secret-test-branch',
    );
    final service = SecretDbService(db, isActive: () => true);
    try {
      await tester.runAsync(db.open);
      final id = await tester.runAsync(() => service.insert('mst_units', {
        'unit_uid': 'fk-unit-uid',
        'unit_code': 'KG',
        'unit_name': 'Kilogram',
      }));
      final table = (await tester.runAsync(() => service.table('mst_items')))!;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SecretDbEditorTab(
          service: service,
          table: table,
          originalRow: null,
          onSaved: () {},
          onCancel: () {},
        )),
      ));
      await _settleIo(tester);
      final referenceField =
          find.byKey(const ValueKey('secret-reference-unit_id'));
      await tester.scrollUntilVisible(referenceField, 180,
        scrollable: find.descendant(of: find.byType(SecretDbEditorTab),
          matching: find.byType(Scrollable)).first);
      await tester.tap(referenceField);
      await _settleIo(tester);
      expect(find.text('$id • Kilogram'), findsOneWidget);
      await tester.tap(find.text('$id • Kilogram'));
      await _settleIo(tester);
      expect(find.text('$id • Kilogram'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      await tester.runAsync(db.close);
      await tester.runAsync(() => folder.delete(recursive: true));
    }
  });

}

// SQLCipher and filesystem futures need real event-loop turns in widget tests.
Future<void> _settleIo(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
