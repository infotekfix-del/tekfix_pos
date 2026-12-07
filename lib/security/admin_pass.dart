// Owner admin password ('admin_pass'): stored only as a salted SHA-256 hash
// with a per-install random salt (same pattern as AutoLockService).
// An old plaintext value is migrated on first use, so the owner keeps the
// same password and is never locked out.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../main.dart' show Db;

class AdminPass {
  AdminPass._();

  static const String kLegacyKey = 'admin_pass';
  static const String kHashKey = 'admin_pass_hash';
  static const String kSaltKey = 'admin_pass_salt';

  /// Factory default the app always seeded; still valid until changed.
  static const String kDefault = 'admin123';

  static String _hash(String salt, String pass) =>
      sha256.convert(utf8.encode('tekfix-adminpass|$salt|$pass')).toString();

  static String _get(String key) =>
      (Db.settings.get(key) ?? '').toString();

  /// Stores [pass] hashed and removes any plaintext copy.
  static Future<void> set(String pass) async {
    final rnd = Random.secure();
    final salt =
        base64Url.encode(List<int>.generate(16, (_) => rnd.nextInt(256)));
    await Db.settings.put(kSaltKey, salt);
    await Db.settings.put(kHashKey, _hash(salt, pass));
    await Db.settings.delete(kLegacyKey);
  }

  /// Moves a plaintext 'admin_pass' to the hashed form (idempotent).
  static Future<void> migrate() async {
    if (!Db.settings.isOpen) return;
    final legacy = Db.settings.get(kLegacyKey);
    if (legacy == null) return;
    if (_get(kHashKey).isEmpty) {
      await set(legacy.toString());
    } else {
      await Db.settings.delete(kLegacyKey);
    }
  }

  /// True when [entered] is the owner admin password.
  static bool verify(String entered) {
    final hash = _get(kHashKey);
    final salt = _get(kSaltKey);
    if (hash.isNotEmpty && salt.isNotEmpty) {
      return _hash(salt, entered) == hash;
    }
    final legacy = Db.settings.get(kLegacyKey);
    final ok = entered == (legacy?.toString() ?? kDefault);
    if (legacy != null) unawaited(migrate());
    return ok;
  }
}
