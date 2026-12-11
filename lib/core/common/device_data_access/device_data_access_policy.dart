/// Read-only diagnostic query specification. No caller-controlled identifiers,
/// filters, field lists or SQL ever reach SQLite.
class DeviceQuerySpec {
  const DeviceQuerySpec({
    required this.id,
    required this.version,
    required this.permission,
    required this.purpose,
    required this.table,
    required this.fields,
    required this.maxRows,
    required this.maxBytes,
    this.allowedParameters = const {},
  });

  final String id;
  final int version;
  final String permission;
  final String purpose;
  final String table;
  final List<String> fields;
  final int maxRows;
  final int maxBytes;
  final Set<String> allowedParameters;
}

/// Approved read-only remote diagnostic projections. Every query is strictly
/// bounded, active-branch-scoped, and produces zero SQLite writes.
abstract final class DeviceDataAccessPolicy {
  static const query = 'device.queue_summary';
  static const replicaStatusQuery = 'device.replica_status';
  static const auditSummaryQuery = 'device.audit_summary';

  static const version = 1;
  static const permission = 'device.diagnostics.queue.read';
  static const purpose = 'sync_diagnostics';
  static const table = 'syn_queue';
  static const fields = ['pending_count'];
  static const countLimit = 1000;
  static const maxBytes = 256;
  static const maxLifetime = Duration(minutes: 5);
  static const timeout = Duration(seconds: 3);

  static const specs = <String, DeviceQuerySpec>{
    query: DeviceQuerySpec(
      id: query,
      version: version,
      permission: permission,
      purpose: purpose,
      table: table,
      fields: fields,
      maxRows: 1,
      maxBytes: maxBytes,
    ),
    replicaStatusQuery: DeviceQuerySpec(
      id: replicaStatusQuery,
      version: 1,
      permission: 'device.diagnostics.sync.read',
      purpose: 'sync_diagnostics',
      table: 'syn_replica_checkpoints',
      fields: [
        'stream_key',
        'epoch',
        'applied_seq',
        'confirmed_ms',
        'pending_commands',
      ],
      maxRows: 32,
      maxBytes: 4096,
    ),
    auditSummaryQuery: DeviceQuerySpec(
      id: auditSummaryQuery,
      version: 1,
      permission: 'device.diagnostics.audit.read',
      purpose: 'audit_diagnostics',
      table: 'sys_audit_events',
      fields: ['entity_type', 'action', 'event_count'],
      maxRows: 50,
      maxBytes: 4096,
      allowedParameters: {'since_ms'},
    ),
  };

  static DeviceQuerySpec? specFor(Object? queryId) =>
      queryId is String ? specs[queryId] : null;

  static Set<String> queriesForTable(String tableName) => {
    for (final spec in specs.values)
      if (spec.table == tableName) spec.id,
  };
}
