import 'dart:convert';
import 'dart:io';

class CloudEcommerceService {
  static Future<({bool ok, String message, String? body})> postJson({
    required String url,
    required String token,
    required Map<String, Object?> payload,
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return (ok: false, message: 'Cloud URL is empty', body: null);
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse(trimmed);
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      if (token.trim().isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${token.trim()}');
      }
      req.add(utf8.encode(jsonEncode(payload)));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      return (ok: ok, message: 'HTTP ${res.statusCode}', body: body);
    } catch (e) {
      return (ok: false, message: '$e', body: null);
    } finally {
      client.close(force: true);
    }
  }

  static Future<({bool ok, String message, List<Map<String, Object?>> orders})> pullStoreOrders({
    required String url,
    required String apiKey,
    required String platform,
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return (ok: false, message: 'Store URL is empty', orders: <Map<String, Object?>>[]);
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse(trimmed);
      final req = await client.getUrl(uri);
      if (apiKey.trim().isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${apiKey.trim()}');
        req.headers.set('X-Api-Key', apiKey.trim());
      }
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return (ok: false, message: 'HTTP ${res.statusCode}', orders: <Map<String, Object?>>[]);
      }
      final decoded = jsonDecode(body);
      final rawList = decoded is List
          ? decoded
          : (decoded is Map && decoded['orders'] is List
              ? decoded['orders'] as List
              : (decoded is Map && decoded['data'] is List ? decoded['data'] as List : const []));
      final parsed = rawList.whereType<Map>().map((e) => Map<String, Object?>.from(e)).toList();
      return (ok: true, message: '$platform: ${parsed.length}', orders: parsed);
    } catch (e) {
      return (ok: false, message: '$e', orders: <Map<String, Object?>>[]);
    } finally {
      client.close(force: true);
    }
  }
}
