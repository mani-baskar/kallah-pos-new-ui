import 'dart:convert';
import 'dart:io';

import 'package:sqflite_common/sqlite_api.dart';

// KALLAH POS — Manual JSON -> SQLite import.
// Nothing is imported automatically when the app starts.
//
// EDIT THIS MAPPING ONLY WHEN YOU ADD A JSON FILE OR CHANGE ITS TARGET TABLE.
// The listed SQLite tables and columns must already exist.
// Import order matters if products depend on categories.
const jsonTableMappings = <JsonTableMapping>[
  JsonTableMapping(
    fileName: 'category.json',
    tableName: 'categories',
    uniqueBy: ['category_id'],
  ),
  JsonTableMapping(
    fileName: 'Products.json',
    tableName: 'products',
    uniqueBy: ['product_id'],
  ),
];

class JsonTableMapping {
  const JsonTableMapping({
    required this.fileName,
    required this.tableName,
    required this.uniqueBy,
  });

  final String fileName;
  final String tableName;

  // Columns used to recognize an existing row and SKIP it.
  // Use a real primary key or unique business key from the SQLite schema.
  final List<String> uniqueBy;
}

class JsonImportReport {
  const JsonImportReport({
    required this.insertedByFile,
    required this.skippedByFile,
  });

  final Map<String, int> insertedByFile;
  final Map<String, int> skippedByFile;

  int get totalInserted =>
      insertedByFile.values.fold(0, (sum, count) => sum + count);

  int get totalSkipped =>
      skippedByFile.values.fold(0, (sum, count) => sum + count);
}

class _PendingImport {
  const _PendingImport(this.mapping, this.rows);

  final JsonTableMapping mapping;
  final List<Map<String, Object?>> rows;
}

/// Call this function EXPLICITLY from a future developer-only action.
///
/// Supply a reader appropriate for the current device:
/// - Flutter assets: (name) => rootBundle.loadString(
///     'lib/core/database/Data Inject/' + name)
///   Requires these JSON assets to be declared in pubspec.yaml and rebuilt.
/// - A device-accessible file: (name) => File(pathToFile).readAsString()
///
/// The database is an ALREADY OPEN SQLite database, owned by app_database.dart.
/// No table creation and no implicit startup import happen here.
/// Importing multiple files is one transaction: an error rolls back all inserts.
Future<JsonImportReport> injectConfiguredJson({
  required Database database,
  required Future<String> Function(String fileName) readJson,
  Set<String>? onlyFiles,
}) async {
  final configuredNames = <String>{};
  for (final mapping in jsonTableMappings) {
    _validateMapping(mapping);
    if (!configuredNames.add(mapping.fileName)) {
      throw StateError('JSON file configured more than once: ${mapping.fileName}');
    }
  }

  if (onlyFiles != null && !configuredNames.containsAll(onlyFiles)) {
    throw ArgumentError('onlyFiles contains a file not registered in jsonTableMappings.');
  }

  final pending = <_PendingImport>[];
  for (final mapping in jsonTableMappings) {
    if (onlyFiles != null && !onlyFiles.contains(mapping.fileName)) {
      continue;
    }
    final content = await readJson(mapping.fileName);
    pending.add(_PendingImport(mapping, _parseRows(content, mapping)));
  }

  final inserted = <String, int>{};
  final skipped = <String, int>{};

  await database.transaction((txn) async {
    for (final batch in pending) {
      final mapping = batch.mapping;
      final table = _quoteIdentifier(mapping.tableName);
      final schema = await txn.rawQuery('PRAGMA table_info($table)');

      if (schema.isEmpty) {
        throw StateError(
          'SQLite table does not exist or has no columns: ${mapping.tableName}',
        );
      }

      final validColumns = <String>{
        for (final column in schema) column['name'] as String,
      };
      final usedColumns = <String>{
        ...mapping.uniqueBy,
        for (final row in batch.rows) ...row.keys,
      };
      for (final column in usedColumns) {
        if (!validColumns.contains(column)) {
          throw StateError(
            'Column $column does not exist in ${mapping.tableName}',
          );
        }
      }

      final uniqueWhere = mapping.uniqueBy
          .map((column) => '${_quoteIdentifier(column)} = ?')
          .join(' AND ');
      var insertCount = 0;
      var skipCount = 0;

      for (final row in batch.rows) {
        // Check BOTH existing SQLite rows and rows imported earlier in
        // this same transaction. Matching rows are never updated or deleted.
        final found = await txn.rawQuery(
          'SELECT 1 FROM $table WHERE $uniqueWhere LIMIT 1',
          [for (final column in mapping.uniqueBy) row[column]],
        );
        if (found.isNotEmpty) {
          skipCount++;
          continue;
        }

        final columns = row.keys.toList(growable: false);
        final placeholders = List.filled(columns.length, '?').join(', ');
        await txn.rawInsert(
          'INSERT INTO $table (${columns.map(_quoteIdentifier).join(', ')}) VALUES ($placeholders)',
          [for (final column in columns) row[column]],
        );
        insertCount++;
      }

      inserted[mapping.fileName] = insertCount;
      skipped[mapping.fileName] = skipCount;
    }
  });

  return JsonImportReport(
    insertedByFile: Map.unmodifiable(inserted),
    skippedByFile: Map.unmodifiable(skipped),
  );
}

/// Convenience for a directory that exists ON THE DEVICE running the app.
/// VS Code's Windows project folder is not visible from an Android device.
/// Use onlyFiles: {'Products.json'} to import one registered file.
Future<JsonImportReport> injectJsonFromDeviceDirectory({
  required Database database,
  required String directoryPath,
  Set<String>? onlyFiles,
}) {
  return injectConfiguredJson(
    database: database,
    readJson: (fileName) => File(
      directoryPath + Platform.pathSeparator + fileName,
    ).readAsString(),
    onlyFiles: onlyFiles,
  );
}

void _validateMapping(JsonTableMapping mapping) {
  if (!RegExp(r'^[A-Za-z0-9_-]+\.json$').hasMatch(mapping.fileName)) {
    throw FormatException('Invalid JSON filename: ${mapping.fileName}');
  }
  _quoteIdentifier(mapping.tableName);
  if (mapping.uniqueBy.isEmpty ||
      mapping.uniqueBy.toSet().length != mapping.uniqueBy.length) {
    throw FormatException(
      'uniqueBy must contain distinct column names: ${mapping.fileName}',
    );
  }
  for (final column in mapping.uniqueBy) {
    _quoteIdentifier(column);
  }
}

List<Map<String, Object?>> _parseRows(
  String content,
  JsonTableMapping mapping,
) {
  final document = jsonDecode(content);
  if (document is! List) {
    throw FormatException('${mapping.fileName} must contain a JSON array.');
  }

  final result = <Map<String, Object?>>[];
  for (var index = 0; index < document.length; index++) {
    final item = document[index];
    if (item is! Map) {
      throw FormatException(
        '${mapping.fileName}: row ${index + 1} is not an object.',
      );
    }

    final row = <String, Object?>{};
    for (final entry in item.entries) {
      if (entry.key is! String) {
        throw FormatException('JSON column names must be text.');
      }
      final column = entry.key as String;
      _quoteIdentifier(column);
      final value = entry.value;

      if (value is bool) {
        row[column] = value ? 1 : 0; // SQLite booleans are stored as 1 / 0.
      } else if (value == null || value is String || value is num) {
        row[column] = value;
      } else {
        throw FormatException(
          '${mapping.fileName}: nested JSON is not a SQLite column value: $column',
        );
      }
    }

    if (row.isEmpty) {
      throw FormatException('${mapping.fileName}: empty row is not allowed.');
    }
    for (final uniqueColumn in mapping.uniqueBy) {
      if (!row.containsKey(uniqueColumn) || row[uniqueColumn] == null) {
        throw FormatException(
          '${mapping.fileName}: missing/null duplicate key $uniqueColumn at row ${index + 1}',
        );
      }
    }
    result.add(row);
  }

  return result;
}

String _quoteIdentifier(String name) {
  // Only ordinary identifiers are allowed. Never interpolate arbitrary
  // untrusted JSON into SQL names. Row VALUES are always parameterized.
  if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name)) {
    throw FormatException('Unsafe SQLite identifier: $name');
  }
  return '"$name"';
}
