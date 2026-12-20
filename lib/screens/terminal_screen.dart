import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:xterm/xterm.dart';

import '../models/host.dart';
import '../services/store.dart';
import '../widgets/extra_keys.dart';
import 'sftp_screen.dart';

enum _Status { connecting, connected, closed }

enum _KeyChoice { cancel, once, save }

/// Whether the screen should be kept on: the option is on, the app is
/// visible (in front, or beside another app in split screen), and the
/// session is open or about to reconnect by itself. Once the session has
/// ended for good the phone may sleep again.
bool screenShouldStayOn({
  required bool option,
  required bool visible,
  required bool sessionOpen,
  required bool reconnectPending,
}) =>
    option && visible && (sessionOpen || reconnectPending);

class _Cancelled implements Exception {
  const _Cancelled();
}

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.host, this.openFiles = false});

  final Host host;

  /// Open the file browser as soon as the first login works.
  final bool openFiles;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> with WidgetsBindingObserver {
  final _terminal = Terminal(maxLines: 10000);
  final _controller = TerminalController();
  final _focus = FocusNode();

  SSHClient? _client;
  SSHSession? _session;
  _Status _status = _Status.connecting;
  late String _title = widget.host.title;
  double _fontSize = 14;
  bool _ctrl = false;
  bool _alt = false;

  /// Each connection attempt gets a number, so callbacks from an older
  /// connection are ignored after a reconnect or disconnect.
  int _generation = 0;
  bool _savedPasswordTried = false;

  /// Password typed in this session, reused when reconnecting.
  String? _typedPassword;

  // Auto-reconnect state.
  bool _loggedInOnce = false; // a login worked on this screen, so retrying makes sense
  bool _userClosed = false; // the user chose Disconnect
  bool _foreground = true;
  bool _visible = true; // resumed, or inactive but on screen (split screen)
  int _retries = 0;
  Timer? _retryTimer;
  static const _retryDelays = [2, 4, 8, 15, 30, 30];

  // Compose bar: a normal text field (autocorrect, dictation) whose text is
  // sent to the terminal as one paste, then Enter.
  bool _composeOpen = false;

  // Keep the screen on (per-host option, also switchable from the menu).
  late bool _keepScreenOn = widget.host.keepScreenOn;
  bool _wakelockOn = false;

  final _compose = TextEditingController();
  final _composeFocus = FocusNode();

  Host get h => widget.host;

  @override
  void initState() {
    super.initState();
    _terminal.onOutput = _onInput;
    _terminal.onResize = (w, ht, pw, ph) {
      try {
        _session?.resizeTerminal(w, ht, pw, ph);
      } catch (_) {}
    };
    _terminal.onTitleChange = (t) {
      if (mounted) setState(() => _title = t.trim().isEmpty ? h.title : t.trim());
    };
    // Programs ring the bell when they want attention (Claude Code can be set
    // to do this when it is waiting for you).
    _terminal.onBell = () => HapticFeedback.vibrate();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    _connect();
  }

  Future<void> _loadPrefs() async {
    final size = double.tryParse(await Store.pref('font_${h.id}') ?? '');
    final compose = await Store.pref('compose_open');
    if (!mounted) return;
    setState(() {
      if (size != null) _fontSize = size;
      _composeOpen = compose == 'true';
    });
  }

  void _setFontSize(double size) {
    setState(() => _fontSize = size.clamp(6, 32).toDouble());
    Store.setPref('font_${h.id}', '$_fontSize');
  }

  void _toggleCompose() {
    setState(() => _composeOpen = !_composeOpen);
    Store.setPref('compose_open', '$_composeOpen');
    if (_composeOpen) {
      _composeFocus.requestFocus();
    } else {
      _focus.requestFocus();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _visible = _foreground || state == AppLifecycleState.inactive;
    if (!_foreground) {
      _retryTimer?.cancel();
      _syncWakelock();
      return;
    }
    // Phones often drop the connection while the app is in the background
    // (iOS always does after a while). Pick up where we left off.
    if (_status == _Status.closed && _canAutoReconnect) {
      _retries = 0;
      _connect();
    } else if (_status == _Status.connected && _transfers == 0) {
      // Not during a file transfer: the ping would queue behind the file's
      // data and time out on a slow link, killing a healthy transfer. A
      // dead connection makes the transfer fail by itself.
      _checkAlive('The connection was lost while the app was in the background.');
    }
    _syncWakelock();
  }

  /// Turns the platform's keep-screen-on flag on or off to match the
  /// current state. Called whenever the status, the app's foreground state
  /// or the option changes. [force] sets it even if it seems unchanged
  /// (after a file transfer has held the screen on by itself).
  void _syncWakelock({bool force = false}) {
    final want = mounted &&
        screenShouldStayOn(
          option: _keepScreenOn,
          visible: _visible,
          sessionOpen: _status != _Status.closed,
          reconnectPending: _retryTimer?.isActive ?? false,
        );
    if (want == _wakelockOn && !force) return;
    _wakelockOn = want;
    WakelockPlus.toggle(enable: want).catchError((Object _) {});
  }

  bool _openedFiles = false;
  int _transfers = 0; // file transfers running in the Files screen

  void _openFiles() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SftpScreen(
        hostId: h.id,
        hostTitle: h.title,
        client: () => _status == _Status.connected ? _client : null,
        onTransferStart: () => _transfers++,
        onTransferEnd: () {
          if (_transfers > 0) _transfers--;
          _syncWakelock(force: true);
        },
        onConnectionSuspect: () {
          // Not during a transfer: requests then wait behind the file's
          // data, so a slow answer is no sign of a dead connection.
          if (_status == _Status.connected && _transfers == 0) {
            _checkAlive('The server stopped answering.');
          }
        },
      ),
    ));
  }

  void _toggleKeepScreenOn() {
    setState(() => _keepScreenOn = !_keepScreenOn);
    _syncWakelock();
    // Remember it for this host (quick connections aren't saved).
    h.keepScreenOn = _keepScreenOn;
    Store.updateHost(h).catchError((Object _) {});
    _snack(_keepScreenOn ? 'The screen stays on while connected to this host' : 'The screen may turn off again');
  }

  /// After a while in the background, or after a network change, the
  /// connection may be dead without either side knowing yet. Ask the server
  /// for a reply, and treat silence as a dropped connection (reported with
  /// [reason]) rather than leaving a frozen screen.
  Future<void> _checkAlive(String reason) async {
    final gen = _generation;
    final client = _client;
    if (client == null) return;
    try {
      await client.ping().timeout(const Duration(seconds: 5));
    } catch (_) {
      // Another check may have handled it already.
      if (gen != _generation || !identical(client, _client)) return;
      client.close();
      _retries = 0;
      _onClosed(gen, reason);
    }
  }

  bool get _canAutoReconnect => h.autoReconnect && _loggedInOnce && !_userClosed;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    if (_wakelockOn) WakelockPlus.disable().catchError((Object _) {});
    _compose.dispose();
    _composeFocus.dispose();
    _generation++;
    _session?.close();
    _client?.close();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- connect

  Future<void> _connect() async {
    final gen = ++_generation;
    _retryTimer?.cancel();
    _userClosed = false;
    _savedPasswordTried = false;
    setState(() => _status = _Status.connecting);
    _syncWakelock();
    _write('\x1b[90mConnecting to ${h.hostname}:${h.port}…\x1b[0m\r\n');

    SSHClient? client;
    try {
      final identities = await _loadIdentities();
      final socket = await SSHSocket.connect(
        h.hostname,
        h.port,
        timeout: const Duration(seconds: 15),
      );
      if (gen != _generation) {
        socket.destroy();
        return;
      }
      final known = SSHKnownHosts.parse(await Store.loadKnownHosts());

      client = SSHClient(
        socket,
        username: h.username,
        identities: identities,
        // Ask for a host key of a type already on record first, as ssh does.
        algorithms: SSHAlgorithms(
          hostkey: known.hostKeyAlgorithms(h.hostname, port: h.port),
        ),
        onVerifyHostKeyBlob: (type, fingerprint, hostKey) =>
            _verifyHostKey(known, fingerprint, hostKey),
        onPasswordRequest: _passwordRequest,
        onUserInfoRequest: _userInfoRequest,
        onUserauthBanner: (banner) =>
            _write(banner.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n')),
        maxPasswordAttempts: 3,
        maxKeyboardInteractiveAttempts: 3,
        keepAliveInterval: const Duration(seconds: 20),
      );
      _client = client;

      await client.authenticated;
      _loggedInOnce = true;
      final session = await client.shell(
        pty: SSHPtyConfig(
          type: 'xterm-256color',
          width: _terminal.viewWidth,
          height: _terminal.viewHeight,
        ),
      );
      if (gen != _generation || !mounted) {
        session.close();
        client.close();
        return;
      }
      _session = session;
      _retries = 0;
      setState(() => _status = _Status.connected);
      if (widget.openFiles && !_openedFiles) {
        _openedFiles = true;
        _openFiles();
      }
      // Not while the Files screen covers the terminal: the keyboard
      // would pop up over it after an automatic reconnect.
      if (ModalRoute.of(context)?.isCurrent ?? true) {
        (_composeOpen ? _composeFocus : _focus).requestFocus();
      }

      const decoder = Utf8Decoder(allowMalformed: true);
      session.stdout.cast<List<int>>().transform(decoder).listen(_terminal.write);
      session.stderr.cast<List<int>>().transform(decoder).listen(_terminal.write);

      session.done.then(
        (_) => _onClosed(gen, 'Connection closed.'),
        onError: (Object e) => _onClosed(gen, _describe(e), error: true),
      );
      client.done.then(
        (_) => _onClosed(gen, 'Connection closed.'),
        onError: (Object e) => _onClosed(gen, _describe(e), error: true),
      );

      // E.g. `zellij attach --create main`: back into the same session
      // after every reconnect.
      final startup = h.startupCommand.trim();
      if (startup.isNotEmpty) {
        session.write(Uint8List.fromList(utf8.encode('$startup\r')));
      }
    } catch (e) {
      client?.close();
      // Retrying can't fix these, so don't reconnect by ourselves after them.
      if (e is _Cancelled || e is SSHAuthError || e is SSHHostkeyError || e is SSHKeyDecodeError) {
        _loggedInOnce = false;
      }
      _onClosed(gen, _describe(e), error: true);
    }
  }

  void _onClosed(int gen, String message, {bool error = false}) {
    if (gen != _generation || _status == _Status.closed) return;
    _session = null;
    _client?.close();
    _client = null;
    if (!mounted) return;
    setState(() {
      _status = _Status.closed;
      _ctrl = false;
      _alt = false;
    });
    final color = error ? '31' : '90';
    _write('\r\n\x1b[${color}m$message\x1b[0m\r\n');
    if (_canAutoReconnect && _foreground && _retries < _retryDelays.length) {
      final delay = _retryDelays[_retries++];
      _write('\x1b[90mReconnecting in $delay s… (press Enter to retry now)\x1b[0m\r\n');
      _retryTimer = Timer(Duration(seconds: delay), () {
        if (mounted && _status == _Status.closed && _canAutoReconnect) _connect();
      });
    } else {
      _write('\x1b[90mPress Enter or tap ⟳ to reconnect.\x1b[0m\r\n');
    }
    _syncWakelock();
  }

  void _disconnect() {
    _userClosed = true;
    _retryTimer?.cancel();
    _generation++;
    _session?.close();
    _client?.close();
    _session = null;
    _client = null;
    if (mounted) setState(() => _status = _Status.closed);
    _syncWakelock();
  }

  String _describe(Object e) {
    if (e is _Cancelled) return 'Cancelled.';
    if (e is SSHAuthFailError) {
      return 'Authentication failed. Check the username, password or key.';
    }
    if (e is SSHAuthAbortError) return 'Login did not complete: ${e.message}';
    if (e is SSHHostkeyError) return 'Host key not accepted. Connection closed.';
    if (e is SSHKeyDecodeError) {
      return 'The private key could not be read. Is the passphrase right?';
    }
    if (e is SocketException) {
      return 'Could not reach ${h.hostname}:${h.port} (${e.message}).';
    }
    if (e is TimeoutException) return 'Timed out connecting to ${h.hostname}.';
    if (e is SSHError) return 'SSH error: $e';
    return 'Error: $e';
  }

  // ---------------------------------------------------------- authentication

  Future<List<SSHKeyPair>?> _loadIdentities() async {
    final pem = h.privateKey?.trim() ?? '';
    if (h.auth != AuthMethod.key || pem.isEmpty) return null;
    String? passphrase = h.passphrase;
    if ((passphrase == null || passphrase.isEmpty) && SSHKeyPair.isEncryptedPem(pem)) {
      passphrase = await _askText(
        title: 'Key passphrase',
        message: 'The private key for ${h.title} is protected by a passphrase.',
      );
      if (passphrase == null) throw const _Cancelled();
    }
    return SSHKeyPair.fromPem(pem, passphrase);
  }

  String? get _knownPassword => h.password ?? _typedPassword;

  Future<String?> _passwordRequest() async {
    if (!_savedPasswordTried && _knownPassword != null) {
      _savedPasswordTried = true;
      return _knownPassword;
    }
    final p = await _askText(title: 'Password', message: h.address);
    if (p != null) _typedPassword = p;
    return p;
  }

  /// Keyboard-interactive login (used by many servers for passwords and
  /// for one-time codes).
  Future<List<String>?> _userInfoRequest(SSHUserInfoRequest request) async {
    final answers = <String>[];
    for (final prompt in request.prompts) {
      final isPassword = !prompt.echo &&
          prompt.promptText.toLowerCase().contains('password');
      if (isPassword && !_savedPasswordTried && _knownPassword != null) {
        _savedPasswordTried = true;
        answers.add(_knownPassword!);
        continue;
      }
      final message = [request.instruction.trim(), prompt.promptText.trim()]
          .where((s) => s.isNotEmpty)
          .join('\n');
      final answer = await _askText(
        title: request.name.trim().isEmpty ? h.address : request.name.trim(),
        message: message,
        obscure: !prompt.echo,
      );
      if (answer == null) return null;
      if (isPassword) _typedPassword = answer;
      answers.add(answer);
    }
    return answers;
  }

  Future<bool> _verifyHostKey(
    SSHKnownHosts known,
    Uint8List fingerprint,
    Uint8List hostKey,
  ) async {
    final fp = utf8.decode(fingerprint, allowMalformed: true);
    final type = SSHHostKey.getType(hostKey);
    final status = known.verify(h.hostname, hostKey, port: h.port);
    switch (status) {
      case SSHKnownHostStatus.known:
        return true;
      case SSHKnownHostStatus.revoked:
        _write('\x1b[31mThe host key of ${h.hostname} has been revoked.\x1b[0m\r\n');
        return false;
      case SSHKnownHostStatus.unknown:
      case SSHKnownHostStatus.changed:
        final changed = status == SSHKnownHostStatus.changed;
        final choice = await _hostKeyDialog(changed: changed, type: type, fingerprint: fp);
        if (choice == _KeyChoice.cancel) return false;
        if (choice == _KeyChoice.save) {
          await _saveHostKey(hostKey, replace: changed);
        }
        return true;
    }
  }

  Future<void> _saveHostKey(Uint8List hostKey, {required bool replace}) async {
    try {
      var text = await Store.loadKnownHosts();
      if (replace) {
        text = SSHKnownHosts.removeHost(text, h.hostname, port: h.port);
      }
      final line = SSHKnownHosts.line(h.hostname, hostKey, port: h.port);
      if (text.isNotEmpty && !text.endsWith('\n')) text += '\n';
      await Store.saveKnownHosts('$text$line\n');
    } catch (e) {
      _write('\x1b[33mCould not save the host key: $e\x1b[0m\r\n');
    }
  }

  // ------------------------------------------------------------------ input

  void _onInput(String data) {
    if (_status == _Status.closed) {
      if (data.contains('\r')) _connect();
      return;
    }
    final session = _session;
    if (session == null) return;
    if (_ctrl) data = _applyCtrl(data);
    if (_alt) data = '\x1b$data';
    if (_ctrl || _alt) {
      setState(() {
        _ctrl = false;
        _alt = false;
      });
    }
    session.write(Uint8List.fromList(utf8.encode(data)));
  }

  /// Turns a typed character into its control code, e.g. "c" → Ctrl+C.
  static String _applyCtrl(String s) {
    if (s.length != 1) return s;
    final c = s.codeUnitAt(0);
    if (c >= 0x61 && c <= 0x7a) return String.fromCharCode(c - 0x60); // a–z
    if (c >= 0x40 && c <= 0x5f) return String.fromCharCode(c - 0x40); // @ A–Z [ \ ] ^ _
    if (c == 0x20) return '\x00'; // Ctrl+Space
    if (c == 0x3f) return '\x7f'; // Ctrl+?
    return s;
  }

  void _sendKey(TerminalKey key) {
    final ctrl = _ctrl;
    final alt = _alt;
    if (ctrl || alt) {
      setState(() {
        _ctrl = false;
        _alt = false;
      });
    }
    _terminal.keyInput(key, ctrl: ctrl, alt: alt);
  }

  Future<void> _sendCompose({bool enter = true}) async {
    final text = _compose.text.replaceAll('\r\n', '\n');
    if (_session == null) {
      _snack('Not connected');
      return;
    }
    if (text.isNotEmpty) {
      // As a paste, so a multi-line message arrives as one message in
      // programs that support bracketed paste (Claude Code, shells, editors).
      _terminal.paste(text);
      _compose.clear();
      if (enter) await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    if (enter) _terminal.textInput('\r');
  }

  Widget _composeBar() {
    return Material(
      color: const Color(0xFF1E1E1E),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 4, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _compose,
                focusNode: _composeFocus,
                minLines: 1,
                maxLines: 6,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(color: Colors.white, fontSize: 15),
                cursorColor: Colors.greenAccent,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Write a message…',
                  hintStyle: const TextStyle(color: Colors.white38),
                  filled: true,
                  fillColor: const Color(0xFF2A2A2A),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Tooltip(
              message: 'Send with Enter (hold: insert without Enter)',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _sendCompose,
                onLongPress: () {
                  HapticFeedback.selectionClick();
                  _sendCompose(enter: false);
                },
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: Icon(Icons.send, color: Colors.greenAccent),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty) _terminal.paste(text);
  }

  Future<void> _copy() async {
    final selection = _controller.selection;
    if (selection == null) {
      _snack('Long-press the text to select it first');
      return;
    }
    await Clipboard.setData(ClipboardData(text: _terminal.buffer.getText(selection)));
    _controller.clearSelection();
    _snack('Copied');
  }

  // --------------------------------------------------------------- dialogs

  void _write(String text) => _terminal.write(text);

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  Future<String?> _askText({
    required String title,
    String? message,
    bool obscure = true,
  }) async {
    if (!mounted) return null;
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message != null && message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(message),
              ),
            TextField(
              controller: controller,
              autofocus: true,
              obscureText: obscure,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<_KeyChoice> _hostKeyDialog({
    required bool changed,
    required String type,
    required String fingerprint,
  }) async {
    if (!mounted) return _KeyChoice.cancel;
    final result = await showDialog<_KeyChoice>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          changed ? Icons.gpp_bad : Icons.verified_user_outlined,
          color: changed ? Colors.red : null,
        ),
        title: Text(changed ? 'Host key has CHANGED' : 'New server'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(changed
                  ? 'The key ${h.hostname} sent does not match the one you '
                      'trusted before. Someone may be intercepting the '
                      'connection, or the server was reinstalled. Continue only '
                      'if you know why it changed.'
                  : 'This is the first connection to ${h.hostname}. To be '
                      'sure it is your server, check that this fingerprint '
                      'matches the server\'s own.'),
              const SizedBox(height: 16),
              Text(type, style: Theme.of(ctx).textTheme.labelLarge),
              const SizedBox(height: 4),
              SelectableText(
                fingerprint,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _KeyChoice.cancel),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, _KeyChoice.once),
            child: const Text('Connect once'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _KeyChoice.save),
            child: Text(changed ? 'Replace key' : 'Trust'),
          ),
        ],
      ),
    );
    return result ?? _KeyChoice.cancel;
  }

  Future<bool> _confirmDisconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disconnect?'),
        content: Text('The session on ${h.hostname} will be closed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Disconnect')),
        ],
      ),
    );
    return ok == true;
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final statusText = switch (_status) {
      _Status.connecting => 'connecting…',
      _Status.connected => h.address,
      _Status.closed => 'disconnected',
    };
    final statusColor = switch (_status) {
      _Status.connecting => Colors.amber,
      _Status.connected => Colors.greenAccent,
      _Status.closed => Colors.redAccent,
    };

    return PopScope(
      canPop: _status == _Status.closed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDisconnect() && mounted) {
          _disconnect();
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: const Color(0xFF1E1E1E),
          foregroundColor: Colors.white,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_title, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
              Row(
                children: [
                  Icon(Icons.circle, size: 8, color: statusColor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      statusText,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            if (_status == _Status.closed)
              IconButton(
                tooltip: 'Reconnect',
                icon: const Icon(Icons.refresh),
                onPressed: _connect,
              ),
            IconButton(
              tooltip: 'Compose bar',
              icon: Icon(_composeOpen ? Icons.edit_off : Icons.edit_note),
              onPressed: _toggleCompose,
            ),
            IconButton(
              tooltip: 'Keyboard',
              icon: const Icon(Icons.keyboard),
              onPressed: () {
                _focus.requestFocus();
                SystemChannels.textInput.invokeMethod<void>('TextInput.show');
              },
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'paste':
                    await _paste();
                  case 'copy':
                    await _copy();
                  case 'bigger':
                    _setFontSize(_fontSize + 1);
                  case 'smaller':
                    _setFontSize(_fontSize - 1);
                  case 'screen':
                    _toggleKeepScreenOn();
                  case 'files':
                    _openFiles();
                  case 'disconnect':
                    _disconnect();
                    _write('\r\n\x1b[90mDisconnected.\x1b[0m\r\n');
                }
              },
              itemBuilder: (_) => [
                if (_status == _Status.connected)
                  const PopupMenuItem(value: 'files', child: Text('Files (SFTP)')),
                const PopupMenuItem(value: 'paste', child: Text('Paste')),
                const PopupMenuItem(value: 'copy', child: Text('Copy selection')),
                const PopupMenuItem(value: 'bigger', child: Text('Larger text')),
                const PopupMenuItem(value: 'smaller', child: Text('Smaller text')),
                CheckedPopupMenuItem(
                  value: 'screen',
                  checked: _keepScreenOn,
                  child: const Text('Keep screen on'),
                ),
                if (_status != _Status.closed)
                  const PopupMenuItem(value: 'disconnect', child: Text('Disconnect')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: TerminalView(
                  _terminal,
                  controller: _controller,
                  focusNode: _focus,
                  autofocus: true,
                  theme: TerminalThemes.defaultTheme,
                  textStyle: TerminalStyle(fontSize: _fontSize),
                  padding: const EdgeInsets.all(4),
                  deleteDetection: true,
                  // Swipes go to zellij/tmux as mouse-wheel scrolling when they
                  // ask for it; never turn them into arrow keys, which would
                  // scroll through an agent's prompt history instead.
                  simulateScroll: false,
                ),
              ),
              if (_composeOpen) _composeBar(),
              ExtraKeysBar(
                ctrl: _ctrl,
                alt: _alt,
                onToggleCtrl: () => setState(() => _ctrl = !_ctrl),
                onToggleAlt: () => setState(() => _alt = !_alt),
                onKey: _sendKey,
                onText: _terminal.textInput,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
