import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/host.dart';

/// A message not sent yet: what is in the compose bar, the messages sent that
/// the server hadn't confirmed, and whether some of the text was one of those
/// and the user hasn't been told.
typedef Draft = ({String text, String unsent, bool unsure});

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

  /// Counts the changes made with [changeHost], for the list of hosts.
  static final hostChanged = ValueNotifier(0);

  /// Changes the saved copy of host [id] with [change], read afresh, so
  /// that edits made to it elsewhere since are kept. Does nothing for a
  /// host that isn't saved, such as a quick connection.
  static Future<void> changeHost(String id, void Function(Host saved) change) async {
    final hosts = await loadHosts();
    final i = hosts.indexWhere((h) => h.id == id);
    if (i < 0) return;
    change(hosts[i]);
    await saveHosts(hosts);
    hostChanged.value++;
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

  static Future<void> removePref(String key) => _storage.delete(key: 'pref_$key');

  /// The message being written to host [id], kept in case the app is closed
  /// meanwhile. Not for a host that isn't saved, such as a quick connection:
  /// it never comes back.
  ///
  static Future<Draft> draft(String id) async {
    final raw = await pref('draft_$id');
    if (raw == null) return (text: '', unsent: '', unsure: false);
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return (
        text: j['text'] as String? ?? '',
        unsent: j['unsent'] as String? ?? '',
        unsure: j['unsure'] as bool? ?? false,
      );
    } catch (_) {
      return (text: raw, unsent: '', unsure: false);
    }
  }

  static Future<void> setDraft(String id, Draft draft) async {
    if (draft.text.trim().isEmpty && draft.unsent.isEmpty) return removePref('draft_$id');
    if ((await loadHosts()).any((h) => h.id == id)) {
      await setPref('draft_$id', jsonEncode({'text': draft.text, 'unsent': draft.unsent, 'unsure': draft.unsure}));
    }
  }

  /// What went wrong with the last logins to host [id]: refused, or cut off
  /// so many times in a row, the last time [at]. `null` after one that worked.
  static Future<({bool refused, int cuts, DateTime at})?> failedLogins(String id) async {
    final parts = (await pref('failed_logins_$id') ?? '').split(' ');
    final ms = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (ms == null) return null;
    return (refused: parts[0] == 'refused', cuts: int.tryParse(parts[0]) ?? 0, at: DateTime.fromMillisecondsSinceEpoch(ms));
  }

  static Future<void> noteRefusedLogin(String id) => _noteLogin(id, 'refused ${DateTime.now().millisecondsSinceEpoch}');

  /// A cut says nothing new about a login that was refused before.
  static Future<void> noteCutLogins(String id, int cuts, DateTime at) async {
    if ((await failedLogins(id))?.refused ?? false) return;
    await _noteLogin(id, '$cuts ${at.millisecondsSinceEpoch}');
  }

  static Future<void> _noteLogin(String id, String what) async {
    if ((await loadHosts()).any((h) => h.id == id)) await setPref('failed_logins_$id', what);
  }

  static Future<void> forgetFailedLogins(String id) async {
    if (await pref('failed_logins_$id') != null) await removePref('failed_logins_$id');
  }

  /// Forgets what is kept about host [id] besides the host itself.
  static Future<void> forget(String id) async {
    for (final key in ['draft_$id', 'font_$id', 'columns_$id', 'sftp_path_$id', 'failed_logins_$id']) {
      await removePref(key);
    }
  }

  /// The hosts whose sessions are open, in order, and the one on screen.
  static Future<({List<String> ids, String? current})> openSessions() async {
    final j = jsonDecode(await pref('open_sessions') ?? '{}') as Map<String, dynamic>;
    return (ids: ((j['ids'] as List?) ?? const []).cast<String>().toList(), current: j['current'] as String?);
  }

  /// Whether the app was opening those sessions again when it ended.
  static Future<bool> reopening() async => await pref('reopening') == 'true';

  static Future<void> setReopening(bool on) => on ? setPref('reopening', 'true') : removePref('reopening');

  static Future<void> setOpenSessions(List<String> ids, String? current) =>
      ids.isEmpty ? removePref('open_sessions') : setPref('open_sessions', jsonEncode({'ids': ids, 'current': current}));
}
