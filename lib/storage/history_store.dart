import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flashshare/logs/log_store.dart';
import 'package:flashshare/models.dart';

class HistoryStore {
  static const _kToken = 'visitor_token';
  static const _kHistory = 'history';
  final SharedPreferences _prefs;

  HistoryStore(this._prefs);

  static Future<HistoryStore> create() async {
    return HistoryStore(await SharedPreferences.getInstance());
  }

  Future<String> getVisitorToken() async {
    var t = _prefs.getString(_kToken);
    if (t == null) {
      t = _genToken();
      await _prefs.setString(_kToken, t);
    }
    return t;
  }

  List<HistoryEntry> getAll() {
    final raw = _prefs.getString(_kHistory);
    if (raw == null) return [];
    try {
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      return list.map(HistoryEntry.fromJson).toList();
    } catch (e) {
      // Corrupted prefs shouldn't crash the UI; start clean — but say so,
      // because "my history disappeared" is otherwise undiagnosable.
      AppLog.error('History preferences are unreadable and were reset: $e',
          source: 'storage');
      return [];
    }
  }

  Future<void> add(HistoryEntry e) async {
    final all = getAll();
    all.insert(0, e);
    await _prefs.setString(
        _kHistory, jsonEncode(all.map((x) => x.toJson()).toList()));
  }

  Future<void> remove(String id) async {
    final all = getAll().where((e) => e.id != id).toList();
    await _prefs.setString(
        _kHistory, jsonEncode(all.map((x) => x.toJson()).toList()));
  }

  Future<void> update(HistoryEntry entry) async {
    final all = getAll()
        .map((e) => e.id == entry.id ? entry : e)
        .toList();
    await _prefs.setString(
        _kHistory, jsonEncode(all.map((x) => x.toJson()).toList()));
  }

  // Cryptographically strong random bytes: the visitor token is an anonymous
  // quota identifier (not a login secret), but predictable identifiers still
  // let one browser exhaust another visitor's quota.
  String _genToken() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(24, (_) => rnd.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
