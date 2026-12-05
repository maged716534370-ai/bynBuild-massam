import 'package:flutter/services.dart';

class NativeHardwareService {
  static const MethodChannel _channel = MethodChannel('com.asm.accountant/native');

  static Future<bool> authenticateBiometric({
    required String title,
    required String subtitle,
    required String cancelLabel,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('authenticateBiometric', {
        'title': title,
        'subtitle': subtitle,
        'cancel': cancelLabel,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<({String name, String address})>> getPairedPrinters() async {
    try {
      final res = await _channel.invokeMethod<List<dynamic>>('getPairedPrinters');
      if (res == null) return [];
      return res.whereType<Map>().map((m) {
        return (
          name: '${m['name'] ?? 'Printer'}',
          address: '${m['address'] ?? ''}',
        );
      }).where((e) => e.address.isNotEmpty).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<({bool ok, String message})> printEscPos({
    required String address,
    required String text,
    bool openDrawer = false,
  }) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('printEscPos', {
        'address': address,
        'text': text,
        'openDrawer': openDrawer,
      });
      return (
        ok: (res?['ok'] as bool?) ?? false,
        message: '${res?['message'] ?? 'Unknown'}',
      );
    } catch (e) {
      return (ok: false, message: '$e');
    }
  }

  static Future<String?> pickTextFile() async {
    try {
      return await _channel.invokeMethod<String>('pickTextFile');
    } catch (_) {
      return null;
    }
  }

  static Future<String?> pickDocumentImage({required bool fromCamera}) async {
    try {
      return await _channel.invokeMethod<String>('pickDocumentImage', {
        'fromCamera': fromCamera,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<String?> getLastLocation() async {
    try {
      return await _channel.invokeMethod<String>('getLastLocation');
    } catch (_) {
      return null;
    }
  }
}
