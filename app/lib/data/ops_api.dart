import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/config.dart';
import 'repo.dart';

/// Admin-only calls to the server's /admin/v1 API (WhatsApp link, backups, locked numbers).
class Ops {
  /// Bumped after an action so the alert banner reloads.
  static final changed = ValueNotifier<int>(0);

  static Uri _u(String p) => Uri.parse('${AppConfig.supabaseUrl}/admin/v1$p');
  static Map<String, String> get _h => {
        'authorization': 'Bearer ${sb.auth.currentSession?.accessToken ?? ''}',
        'content-type': 'application/json',
      };

  static Future<Map<String, dynamic>> _call(String method, String path, [Object? body]) async {
    final r = method == 'GET'
        ? await http.get(_u(path), headers: _h)
        : await http.post(_u(path), headers: _h, body: jsonEncode(body ?? {}));
    final j = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
    if (r.statusCode >= 400) throw Exception(j['message'] ?? 'Request failed (${r.statusCode})');
    return j;
  }

  static Future<Map<String, dynamic>> status() => _call('GET', '/status');
  static Future<Map<String, dynamic>> waConnect() => _call('POST', '/whatsapp/connect');
  static Future<Map<String, dynamic>> waLogout() => _call('POST', '/whatsapp/logout');
  static Future<void> waTest() => _call('POST', '/whatsapp/test');
  static Future<void> createBackup() => _call('POST', '/backups');
  static Future<void> unlock(String phone) => _call('POST', '/locks/unlock', {'phone': phone});
  static Future<String> backupUrl(String name) async {
    final j = await _call('POST', '/backups/${Uri.encodeComponent(name)}/link');
    return '${AppConfig.supabaseUrl}${j['url']}';
  }
}
