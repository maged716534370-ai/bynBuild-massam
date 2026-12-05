import 'dart:convert';
import 'dart:io';
import 'dart:math';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';

class LanSyncService {
  LanSyncService._();
  static final LanSyncService instance = LanSyncService._();

  HttpServer? _server;
  String? pairingCode;
  DateTime? expiresAt;
  String localIp = '127.0.0.1';
  int port = 8765;

  bool get isRunning => _server != null;

  Future<String> detectLocalIp() async {
    try {
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.address.startsWith('169.254')) {
            localIp = addr.address;
            return localIp;
          }
        }
      }
    } catch (_) {}
    return localIp;
  }

  Future<({String ip, int port, String code, DateTime expires})> startHostServer({
    required String deviceName,
  }) async {
    await stopHostServer();
    await detectLocalIp();

    final code = (100000 + Random().nextInt(900000)).toString();
    final exp = DateTime.now().add(const Duration(minutes: 10));
    pairingCode = code;
    expiresAt = exp;

    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server!.listen((HttpRequest req) async {
      try {
        if (req.uri.path == '/ping') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'app': 'ASM_2026', 'host': deviceName}));
          await req.response.close();
          return;
        }

        if (req.uri.path == '/sync') {
          final reqCode = req.uri.queryParameters['code'] ?? '';
          if (reqCode != pairingCode || expiresAt == null || DateTime.now().isAfter(expiresAt!)) {
            req.response
              ..statusCode = 403
              ..write(jsonEncode({'error': 'رمز الربط غير صحيح أو منتهي الصلاحية'}));
            await req.response.close();
            return;
          }

          final d = await AsmDatabase.instance.db;
          await d.insert('linked_devices', {
            'device_name': req.uri.queryParameters['client'] ?? 'LAN Client',
            'role': 'lan_sync',
            'pairing_code': reqCode,
            'ip_address': req.connectionInfo?.remoteAddress.address ?? '',
            'expires_at': expiresAt!.toIso8601String(),
            'status': 'synced',
            'last_seen': AsmFormatters.isoNow(),
          });

          final snapshot = await AsmDatabase.instance.exportBackupJson();
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(snapshot);
          await req.response.close();
          return;
        }

        req.response
          ..statusCode = 404
          ..write('Not Found');
        await req.response.close();
      } catch (_) {
        try {
          req.response.statusCode = 500;
          await req.response.close();
        } catch (_) {}
      }
    });

    return (ip: localIp, port: port, code: code, expires: exp);
  }

  Future<void> stopHostServer() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<int> syncFromHost({
    required String hostIp,
    required String code,
    required String clientName,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse('http://$hostIp:$port/sync?code=${Uri.encodeComponent(code)}&client=${Uri.encodeComponent(clientName)}');
      final req = await client.getUrl(uri);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw Exception('فشل الربط الشبكي (${res.statusCode}): $body');
      }
      return await AsmDatabase.instance.restoreBackupJson(body);
    } finally {
      client.close(force: true);
    }
  }
}
