// lib/services/auth_service.dart
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:hive_flutter/hive_flutter.dart';

class AuthService {
  static const String usersBoxName = 'users';

  /// Initialize Hive users box (call once during startup)
  static Future<void> init() async {
    if (!Hive.isBoxOpen(usersBoxName)) await Hive.openBox(usersBoxName);
  }

  /// Generate a cryptographically-random salt (hex)
  static String _generateSalt([int bytes = 16]) {
    final rng = Random.secure();
    final b = List<int>.generate(bytes, (_) => rng.nextInt(256));
    return base64Url.encode(b);
  }

  /// Compute HMAC-SHA256(salt + password) -> hex string
  static String _computeHash(String salt, String password) {
    final key = utf8.encode(salt);
    final msg = utf8.encode(password);
    final hmac = Hmac(sha256, key);
    final digest = hmac.convert(msg);
    return digest.toString();
  }

  /// Register a new user. Returns true if created, false if username exists.
  static Future<bool> register(String username, String password) async {
    final box = Hive.box(usersBoxName);
    if (box.containsKey(username)) return false;
    final salt = _generateSalt();
    final hash = _computeHash(salt, password);
    await box.put(username, {'salt': salt, 'hash': hash});
    return true;
  }

  /// Validate credentials. Returns true if OK.
  static Future<bool> login(String username, String password) async {
    final box = Hive.box(usersBoxName);
    if (!box.containsKey(username)) return false;
    final rec = box.get(username) as Map;
    final salt = rec['salt'] as String;
    final stored = rec['hash'] as String;
    final hash = _computeHash(salt, password);
    return hash == stored;
  }

  /// Change password (returns true if successful)
  static Future<bool> changePassword(String username, String newPassword) async {
    final box = Hive.box(usersBoxName);
    if (!box.containsKey(username)) return false;
    final salt = _generateSalt();
    final hash = _computeHash(salt, newPassword);
    await box.put(username, {'salt': salt, 'hash': hash});
    return true;
  }

  /// Remove a user (not recommended if they have tasks)
  static Future<void> deleteUser(String username) async {
    final box = Hive.box(usersBoxName);
    await box.delete(username);
  }

  /// List all usernames (if needed)
  static List<String> users() {
    final box = Hive.box(usersBoxName);
    return box.keys.cast<String>().toList();
  }
}
