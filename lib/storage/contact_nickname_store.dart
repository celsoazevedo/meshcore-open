import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'prefs_manager.dart';

/// Names the user gives contacts, kept in the app per radio: a contact's next
/// advert overwrites the name on the radio.
class ContactNicknameStore {
  static const String _keyPrefix = 'contact_nicknames';

  /// Counts saves, so open screens can reload.
  static final ValueNotifier<int> saves = ValueNotifier(0);

  static String? _key(String radioKeyHex) => radioKeyHex.length > 10
      ? '$_keyPrefix${radioKeyHex.substring(0, 10)}'
      : null;

  /// Nicknames by contact public key.
  static Map<String, String> load(String radioKeyHex) {
    final key = _key(radioKeyHex);
    final json = key == null ? null : PrefsManager.instance.getString(key);
    if (json == null) return {};
    try {
      return Map<String, String>.from(jsonDecode(json) as Map);
    } catch (_) {
      return {};
    }
  }

  /// An empty [nickname] goes back to the contact's own name.
  static Future<void> set(
    String radioKeyHex,
    String contactKeyHex,
    String nickname,
  ) async {
    final key = _key(radioKeyHex);
    if (key == null) return;
    final nicknames = load(radioKeyHex)..remove(contactKeyHex);
    if (nickname.isNotEmpty) nicknames[contactKeyHex] = nickname;
    await PrefsManager.instance.setString(key, jsonEncode(nicknames));
    saves.value++;
  }
}
