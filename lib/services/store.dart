import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/host.dart';

/// Everything is kept in the platform's secure storage: the iOS Keychain
/// and, on Android, values encrypted with a key held in the Android Keystore.
class Store {
  static const _storage = FlutterSecureStorage();
  static const _hostsKey = 'hosts_v1';
  static const _knownHostsKey = 'known_hosts_v1';

  static Future<List<Host>> loadHosts() async {
    final raw = await _storage.read(key: _hostsKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => Host.fromJson(e as Map<String, dynamic>)).toList();
  }

  static Future<void> saveHosts(List<Host> hosts) => _storage.write(
        key: _hostsKey,
        value: jsonEncode(hosts.map((h) => h.toJson()).toList()),
      );

  /// Saves one changed host in place (matched by id). Does nothing for a
  /// host that isn't saved, such as a quick connection.
  /// Changes the saved copy of host [id] with [change], read afresh, so
  /// that edits made to it elsewhere since are kept.
  static Future<void> changeHost(String id, void Function(Host saved) change) async {
    final hosts = await loadHosts();
    final i = hosts.indexWhere((h) => h.id == id);
    if (i < 0) return;
    change(hosts[i]);
    await saveHosts(hosts);
  }

  static Future<void> updateHost(Host host) async {
    final hosts = await loadHosts();
    final i = hosts.indexWhere((h) => h.id == host.id);
    if (i < 0) return;
    hosts[i] = host.copy();
    await saveHosts(hosts);
  }

  /// OpenSSH `known_hosts` text of the host keys the user has accepted.
  static Future<String> loadKnownHosts() async =>
      await _storage.read(key: _knownHostsKey) ?? '';

  static Future<void> saveKnownHosts(String text) =>
      _storage.write(key: _knownHostsKey, value: text);

  /// Small per-host and app preferences (font size, compose bar).
  static Future<String?> pref(String key) => _storage.read(key: 'pref_$key');

  static Future<void> setPref(String key, String value) =>
      _storage.write(key: 'pref_$key', value: value);
}
