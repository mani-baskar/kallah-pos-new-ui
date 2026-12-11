import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'secret_db_export_service.dart';
import 'secret_db_service.dart';

class SecretDbExportTab extends StatefulWidget {
  const SecretDbExportTab({super.key, required this.service});
  final SecretDbService service;
  @override
  State<SecretDbExportTab> createState() => _SecretDbExportTabState();
}

class _SecretDbExportTabState extends State<SecretDbExportTab> {
  static const MethodChannel _publicDownloads =
      MethodChannel('kallah/secret_db_exports');

  late final Future<List<String>> names;
  final exported = <String>[];
  String? selected;
  String? message;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    names = widget.service.tableNames();
  }

  Future<void> _export({required bool all}) async {
    if (busy || (!all && selected == null)) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(all ? 'Export ALL SQLite tables?' : 'Export this SQLite table?'),
        content: const Text(
          'CSV and ZIP exports are NOT encrypted and may contain customer, '
          'financial and internal data. Only export to a trusted device. Continue?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Export')),
        ],
      ),
    );
    if (approved != true) return;
    setState(() { busy = true; message = null; });
    File? temporary;
    try {
      final exporter = SecretDbExportService(widget.service);
      final directory = await getTemporaryDirectory();
      temporary = all
          ? await exporter.allTablesZip(directory)
          : await exporter.selectedCsv(selected!, directory);
      final base = temporary.uri.pathSegments.last;
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final filename = '${stamp}_$base';
      String savedLocation;

      if (Platform.isAndroid) {
        // path_provider.getDownloadsDirectory() can point to an app-private
        // directory on Android. MediaStore saves to the PUBLIC Downloads
        // collection, visible in Files / Downloads on Android 10+.
        final uri = await _publicDownloads.invokeMethod<String>(
          'saveToPublicDownloads',
          <String, String>{
            'sourcePath': temporary.path,
            'displayName': filename,
          },
        );
        if (uri == null || Uri.tryParse(uri)?.scheme != 'content') {
          throw StateError('Android did not confirm a public Downloads file.');
        }
        savedLocation = 'Downloads/$filename';
      } else {
        // Windows keeps using its normal user Downloads directory.
        final downloads = await getDownloadsDirectory();
        if (downloads == null) {
          throw StateError('Downloads folder unavailable on this device.');
        }
        if (!await downloads.exists()) {
          await downloads.create(recursive: true);
        }
        final saved = await temporary.copy(
          '${downloads.path}${Platform.pathSeparator}$filename',
        );
        savedLocation = saved.path;
      }

      if (!mounted) return;
      setState(() {
        message = Platform.isAndroid
            ? 'Saved to Downloads: $filename. Open Files > Downloads.'
            : 'Saved to $savedLocation';
        exported.insert(0, savedLocation);
      });
    } catch (e) {
      if (mounted) {
        setState(() => message =
            'Could not write to Downloads: $e. No download is claimed.');
      }
    } finally {
      try { if (temporary != null && await temporary.exists()) await temporary.delete(); }
      catch (_) { /* best-effort removal of plaintext temporary export */ }
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
        future: names,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Text('Cannot list tables: ${snapshot.error}'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final tables = snapshot.requireData;
          final accent = Color.lerp(colors.surface, colors.primary, 0.12)!;
          final subtle = Color.lerp(colors.surface, colors.primary, 0.04)!;
          final border = Color.lerp(
              colors.outlineVariant, colors.primary, 0.12)!;

          return ListView(
            key: const ValueKey('secret-export-overview'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            children: [
              Row(
                children: [
                  Icon(Icons.file_download_outlined,
                      size: 23, color: colors.primary),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Export & Insights',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${tables.length} SQLite tables available for export',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                key: ValueKey(selected),
                initialValue: selected,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Select a table',
                  filled: true,
                  fillColor: colors.surface,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 15, vertical: 14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                items: tables
                    .map(
                      (name) => DropdownMenuItem(
                        value: name,
                        child: Text(
                          name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: busy
                    ? null
                    : (name) => setState(() => selected = name),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 48,
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('secret-export-selected'),
                  onPressed: busy || selected == null
                      ? null
                      : () => _export(all: false),
                  icon: const Icon(Icons.description_outlined, size: 20),
                  label: const Text('Export Selected CSV'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('secret-export-all'),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: colors.primary,
                    disabledBackgroundColor: colors.surfaceContainerHighest,
                  ),
                  onPressed: busy || tables.isEmpty
                      ? null
                      : () => _export(all: true),
                  icon: const Icon(Icons.archive_outlined, size: 20),
                  label: const Text(
                    'Export All CSV in ZIP',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (busy) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(),
              ],
              if (message != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: subtle,
                    border: Border.all(color: border),
                  ),
                  child: SelectableText(
                    message!,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
              const SizedBox(height: 25),
              Row(
                children: [
                  Icon(Icons.history_outlined,
                      size: 22, color: colors.primary),
                  const SizedBox(width: 9),
                  Text(
                    'Exports in this session',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (exported.isEmpty)
                Container(
                  key: const ValueKey('secret-export-empty-state'),
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 27, 20, 28),
                  decoration: BoxDecoration(
                    color: subtle,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Icon(
                          Icons.folder_copy_outlined,
                          size: 50,
                          color: Color.lerp(
                              colors.surface, colors.primary, 0.63),
                        ),
                      ),
                      const SizedBox(height: 17),
                      Text(
                        'No exports saved yet',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        'Your exported files will appear here.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border.all(color: border),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      for (var index = 0;
                          index < exported.length;
                          index++) ...[
                        if (index > 0)
                          Divider(
                            height: 1,
                            indent: 12,
                            endIndent: 12,
                            color: colors.outlineVariant,
                          ),
                        ListTile(
                          leading: Icon(Icons.file_present_outlined,
                              color: colors.primary),
                          title: Text(
                            exported[index]
                                .split(Platform.pathSeparator)
                                .last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            exported[index],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline,
                        size: 18, color: colors.onSurfaceVariant),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Export All creates one ZIP containing a CSV for '
                        'each SQLite table. SQLCipher keys and the database '
                        'file are never included. Android 10+ saves them '
                        'to the public Downloads folder, visible in Files.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}
