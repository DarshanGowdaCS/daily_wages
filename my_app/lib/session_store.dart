import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the signed-in session and profile on the device between app starts.
abstract class SessionStore {
  Future<Map<String, Object?>?> load();
  Future<void> save(Map<String, Object?> data);
}

class PrefsSessionStore implements SessionStore {
  static const _key = 'kaamnow_session';

  @override
  Future<Map<String, Object?>?> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map<String, Object?> ? decoded : null;
  }

  @override
  Future<void> save(Map<String, Object?> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(data));
  }
}

/// In-memory store for tests.
class MemorySessionStore implements SessionStore {
  Map<String, Object?>? data;

  @override
  Future<Map<String, Object?>?> load() async => data;

  @override
  Future<void> save(Map<String, Object?> value) async =>
      data = jsonDecode(jsonEncode(value)) as Map<String, Object?>;
}
