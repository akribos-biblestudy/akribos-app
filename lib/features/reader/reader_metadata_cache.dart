import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Small navigation snapshots per server and signed-in account (or guest).
/// Callers must establish the account before reading or writing a snapshot.
class ReaderMetadataCache {
  ReaderMetadataCache(Uri origin, String? userId)
    : _scope = base64Url.encode(
        utf8.encode(jsonEncode([origin.origin, userId])),
      );

  final String _scope;
  static const _storage = FlutterSecureStorage();

  String _key(String name) =>
      'akribos.reader.metadata.v1.$_scope.${Uri.encodeComponent(name)}';

  Future<Object?> read(String name) async {
    try {
      final stored = await _storage.read(key: _key(name));
      return stored == null ? null : jsonDecode(stored);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String name, Object? value) async {
    try {
      await _storage.write(key: _key(name), value: jsonEncode(value));
    } catch (_) {
      // The server result is still usable if local storage is unavailable.
    }
  }
}
