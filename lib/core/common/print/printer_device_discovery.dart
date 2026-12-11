import 'dart:async';
import 'dart:io';

import 'print_engine.dart';
import 'printer_models.dart';

abstract final class PrinterDeviceDiscovery {
  static Future<List<DiscoveredPrinter>> installedPrinters() =>
      PrintEngine.listPrinters();

  /// Reachability does not prove ESC/POS compatibility.
  static Future<void> probe(PrinterProfile profile) async {
    profile.validate();
    if (profile.transport != PrinterTransport.escposNetwork) {
      throw ArgumentError('Select a direct network profile');
    }
    final socket = await Socket.connect(
      profile.endpoint,
      profile.port,
      timeout: const Duration(seconds: 4),
    );
    socket.destroy();
  }

  static String? subnetPrefixOf(String? ip) {
    if (ip == null) return null;
    final clean = ip.trim();
    if (!PrinterProfile.isPrivateIpv4(clean)) return null;
    return clean.split('.').take(3).join('.');
  }

  static Future<List<String>> localIpv4Addresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );

    int interfaceScore(NetworkInterface nic, String ip) {
      final name = nic.name.toLowerCase();
      var score = ip.startsWith('169.254.') ? 200 : 100;
      if (name.contains('wlan') ||
          name.contains('wi-fi') ||
          name.contains('wifi') ||
          name.startsWith('en') ||
          name.startsWith('eth') ||
          name.contains('ethernet') ||
          name.contains('ap')) {
        score -= 50;
      }
      if (name.contains('rmnet') ||
          name.contains('tun') ||
          name.contains('ppp') ||
          name.contains('veth') ||
          name.contains('wsl') ||
          name.contains('vmware') ||
          name.contains('vbox') ||
          name.contains('docker')) {
        score += 100;
      }
      return score;
    }

    final ranked = <({String ip, int score})>[];
    final seen = <String>{};
    for (final nic in interfaces) {
      for (final addr in nic.addresses) {
        final ip = addr.address.trim();
        if (!PrinterProfile.isPrivateIpv4(ip) || !seen.add(ip)) continue;
        ranked.add((ip: ip, score: interfaceScore(nic, ip)));
      }
    }
    ranked.sort((a, b) => a.score.compareTo(b.score));
    return ranked.map((e) => e.ip).toList(growable: false);
  }

  /// Scans the local Wi-Fi / LAN `/24` subnet for ESC/POS printers and other
  /// active hosts without spawning any external tools.
  static Future<List<LanNetworkDevice>> scanLocalNetwork({
    int port = 9100,
    String? hintIp,
    void Function(int scanned, int total)? onProgress,
  }) async {
    final targetPort = (port >= 1 && port <= 65535) ? port : 9100;
    final localIps = await localIpv4Addresses();
    final selfIps = localIps.toSet();

    final prefixes = <String>[];
    final hintPrefix = subnetPrefixOf(hintIp);
    if (hintPrefix != null) prefixes.add(hintPrefix);

    for (final ip in localIps) {
      if (ip.startsWith('169.254.')) continue;
      final prefix = subnetPrefixOf(ip);
      if (prefix != null && !prefixes.contains(prefix)) {
        prefixes.add(prefix);
        if (prefixes.length >= 2) break;
      }
    }
    if (prefixes.isEmpty) {
      for (final ip in localIps) {
        final prefix = subnetPrefixOf(ip);
        if (prefix != null && !prefixes.contains(prefix)) {
          prefixes.add(prefix);
          break;
        }
      }
    }
    if (prefixes.isEmpty) {
      throw StateError('Connect to Wi-Fi or LAN first to scan nearby devices.');
    }

    final candidates = <String>[];
    for (final prefix in prefixes) {
      for (var host = 1; host <= 254; host++) {
        final ip = '$prefix.$host';
        if (!selfIps.contains(ip)) candidates.add(ip);
      }
    }

    final discovered = <LanNetworkDevice>[];
    var scanned = 0;
    const batchSize = 48;
    for (var i = 0; i < candidates.length; i += batchSize) {
      final batch = candidates.sublist(
        i,
        (i + batchSize).clamp(0, candidates.length),
      );
      final results = await Future.wait(
        batch.map((ip) => _probeHost(ip, targetPort)),
      );
      for (final item in results) {
        if (item != null) discovered.add(item);
      }
      scanned += batch.length;
      onProgress?.call(scanned, candidates.length);
    }

    final resolved = List<LanNetworkDevice>.of(discovered);
    final resolveCount = resolved.length.clamp(0, 24);
    if (resolveCount > 0) {
      final hosts = await Future.wait(
        List.generate(resolveCount, (index) async {
          final ip = resolved[index].ip;
          try {
            final rev = await InternetAddress(
              ip,
            ).reverse().timeout(const Duration(milliseconds: 250));
            final h = rev.host.trim();
            return (h.isNotEmpty && h != ip) ? h : null;
          } catch (_) {
            return null;
          }
        }),
      );
      for (var i = 0; i < resolveCount; i++) {
        final h = hosts[i];
        if (h != null) {
          final prev = resolved[i];
          resolved[i] = LanNetworkDevice(
            ip: prev.ip,
            hostname: h,
            openPrinterPort: prev.openPrinterPort,
            openWebPort: prev.openWebPort,
            latencyMs: prev.latencyMs,
          );
        }
      }
    }

    int compareIpv4(String a, String b) {
      final pa = a.split('.').map(int.parse).toList();
      final pb = b.split('.').map(int.parse).toList();
      for (var i = 0; i < 4; i++) {
        if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
      }
      return 0;
    }

    int deviceRank(LanNetworkDevice d) {
      if (d.isEscPosReady) return 0;
      if (d.isPrinterCandidate) return 1;
      if (d.openWebPort) return 2;
      return 3;
    }

    resolved.sort((a, b) {
      final r = deviceRank(a).compareTo(deviceRank(b));
      return r != 0 ? r : compareIpv4(a.ip, b.ip);
    });
    return resolved;
  }

  static Future<LanNetworkDevice?> _probeHost(String ip, int targetPort) async {
    final sw = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        ip,
        targetPort,
        timeout: const Duration(milliseconds: 360),
      );
      socket.destroy();
      sw.stop();
      return LanNetworkDevice(
        ip: ip,
        openPrinterPort: targetPort,
        latencyMs: sw.elapsedMilliseconds,
      );
    } on SocketException catch (e) {
      sw.stop();
      final code = e.osError?.errorCode;
      final msg = e.message.toLowerCase();
      final refused =
          code == 111 ||
          code == 61 ||
          code == 10061 ||
          msg.contains('refused');
      if (!refused) return null;

      int? printerPort;
      var webOpen = false;
      for (final p in const [631, 515, 80]) {
        if (p == targetPort) continue;
        try {
          final s = await Socket.connect(
            ip,
            p,
            timeout: const Duration(milliseconds: 200),
          );
          s.destroy();
          if (p == 80) {
            webOpen = true;
          } else {
            printerPort ??= p;
          }
          break;
        } catch (_) {}
      }
      return LanNetworkDevice(
        ip: ip,
        openPrinterPort: printerPort,
        openWebPort: webOpen,
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (_) {
      return null;
    }
  }
}
