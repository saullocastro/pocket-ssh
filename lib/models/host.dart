enum AuthMethod { password, key }

/// A saved SSH connection profile (like a PuTTY "saved session").
class Host {
  Host({
    String? id,
    this.label = '',
    required this.hostname,
    this.port = 22,
    required this.username,
    this.auth = AuthMethod.password,
    this.password,
    this.privateKey,
    this.passphrase,
    this.startupCommand = '',
    this.autoReconnect = true,
    this.keepScreenOn = false,
  }) : id = id ?? DateTime.now().microsecondsSinceEpoch.toString();

  final String id;
  String label;
  String hostname;
  int port;
  String username;
  AuthMethod auth;

  /// Saved password. `null` means "ask every time".
  String? password;

  /// OpenSSH / PEM private key text, for key authentication.
  String? privateKey;

  /// Passphrase of [privateKey]. `null` or empty means "ask if needed".
  String? passphrase;

  /// Typed into the shell right after login, e.g. `zellij attach --create main`.
  String startupCommand;

  /// Reconnect by itself after the connection drops (and when returning to
  /// the app), as long as the last login worked.
  bool autoReconnect;

  /// Keep the phone's screen from turning off while a session with this
  /// host is open on screen (connected, or reconnecting by itself).
  bool keepScreenOn;

  String get title => label.trim().isNotEmpty ? label.trim() : '$username@$hostname';

  String get address => port == 22 ? '$username@$hostname' : '$username@$hostname:$port';

  /// Whether [other] logs in to the same server in the same way.
  bool logsInAs(Host other) =>
      hostname == other.hostname &&
      port == other.port &&
      username == other.username &&
      auth == other.auth &&
      password == other.password &&
      privateKey == other.privateKey &&
      passphrase == other.passphrase;

  Host copy({String? id}) => Host(
        id: id ?? this.id,
        label: label,
        hostname: hostname,
        port: port,
        username: username,
        auth: auth,
        password: password,
        privateKey: privateKey,
        passphrase: passphrase,
        startupCommand: startupCommand,
        autoReconnect: autoReconnect,
        keepScreenOn: keepScreenOn,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'hostname': hostname,
        'port': port,
        'username': username,
        'auth': auth.name,
        'password': password,
        'privateKey': privateKey,
        'passphrase': passphrase,
        'startupCommand': startupCommand,
        'autoReconnect': autoReconnect,
        'keepScreenOn': keepScreenOn,
      };

  factory Host.fromJson(Map<String, dynamic> j) => Host(
        id: j['id'] as String?,
        label: (j['label'] as String?) ?? '',
        hostname: j['hostname'] as String,
        port: (j['port'] as num?)?.toInt() ?? 22,
        username: j['username'] as String,
        auth: AuthMethod.values.firstWhere(
          (a) => a.name == j['auth'],
          orElse: () => AuthMethod.password,
        ),
        password: j['password'] as String?,
        privateKey: j['privateKey'] as String?,
        passphrase: j['passphrase'] as String?,
        startupCommand: (j['startupCommand'] as String?) ?? '',
        autoReconnect: (j['autoReconnect'] as bool?) ?? true,
        keepScreenOn: (j['keepScreenOn'] as bool?) ?? false,
      );

  /// Parses quick-connect text such as `user@host`, `user@host:2222`
  /// or `user@[::1]:22`. Returns null if it can't be read.
  static Host? parseQuick(String text) {
    final t = text.trim();
    final at = t.lastIndexOf('@');
    if (at <= 0 || at == t.length - 1) return null;
    final user = t.substring(0, at);
    var rest = t.substring(at + 1);
    var port = 22;
    if (rest.startsWith('[')) {
      final end = rest.indexOf(']');
      if (end < 0) return null;
      final after = rest.substring(end + 1);
      if (after.startsWith(':')) {
        port = int.tryParse(after.substring(1)) ?? -1;
      }
      rest = rest.substring(1, end);
    } else if (':'.allMatches(rest).length == 1) {
      final i = rest.indexOf(':');
      port = int.tryParse(rest.substring(i + 1)) ?? -1;
      rest = rest.substring(0, i);
    }
    if (rest.isEmpty || port < 1 || port > 65535) return null;
    return Host(hostname: rest, port: port, username: user);
  }
}
