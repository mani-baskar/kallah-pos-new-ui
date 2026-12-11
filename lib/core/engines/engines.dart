/// Unified barrel exporting all Work 1 proven shared backend, database,
/// hardware, sync, and security engines for clean Feature-First imports.
///
/// Internal engine implementations remain at their original paths under
/// `lib/core/common/`, `lib/core/database/`, and `lib/activation/` so 100%
/// of existing production backend logic and unit tests stay unbroken.
library;

export '../../activation/activation_service.dart';
export '../../activation/secure_device_store.dart';
export '../common/app_data_provider.dart';
export '../common/barcode/barcode_engine.dart';
export '../common/controlling/controlling_engine.dart';
export '../common/device_data_access/device_data_access_policy.dart';
export '../common/device_data_access/device_data_request_engine.dart';
export '../common/document_share/document_share_engine.dart';
export '../common/feature_json_store.dart';
export '../common/image_process/image_process_engine.dart';
export '../common/image_process/media_sync_service.dart';
export '../common/instagram_share.dart';
export '../common/migration_manager/migration_manager.dart';
export '../common/module_foundation/module_foundation.dart';
export '../common/notification/notification_engine.dart';
export '../common/notification/notification_models.dart';
export '../common/notification/notification_native_adapter.dart';
export '../common/print/print_engine.dart';
export '../common/print/printer_models.dart';
export '../common/print/printer_service.dart';
export '../common/regional_name_service.dart';
export '../common/scan/scan_engine.dart';
export '../common/speech_to_text/speech_to_text_engine.dart';
export '../common/sync/business_transaction/business_transaction_engine.dart';
export '../common/sync/infrastructure/infrastructure_engine.dart';
export '../common/sync/sync_policy.dart';
export '../common/sync/system_sync/system_sync_engine.dart';
export '../common/whatsapp_share.dart';
export '../config/app_environment.dart';
export '../database/app_database.dart';
export '../database/database_tables.dart';
