import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../models/host.dart';
import '../services/store.dart';
import '../widgets/extra_keys.dart';

enum _Status { connecting, connected, closed }

enum _KeyChoice { cancel, once, save }

class _Cancelled implements Exception {
  const _Cancelled();
}

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.host});

  final Host host;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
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
    _connect();
  }

  @override
  void dispose() {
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
    _savedPasswordTried = false;
    setState(() => _status = _Status.connecting);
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
      setState(() => _status = _Status.connected);
      _focus.requestFocus();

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
    } catch (e) {
      client?.close();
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
    _write('\r\n\x1b[${color}m$message\x1b[0m\r\n'
        '\x1b[90mPress Enter or tap ⟳ to reconnect.\x1b[0m\r\n');
  }

  void _disconnect() {
    _generation++;
    _session?.close();
    _client?.close();
    _session = null;
    _client = null;
    if (mounted) setState(() => _status = _Status.closed);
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
                    setState(() => _fontSize = (_fontSize + 1).clamp(8, 32));
                  case 'smaller':
                    setState(() => _fontSize = (_fontSize - 1).clamp(8, 32));
                  case 'disconnect':
                    _disconnect();
                    _write('\r\n\x1b[90mDisconnected.\x1b[0m\r\n');
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'paste', child: Text('Paste')),
                const PopupMenuItem(value: 'copy', child: Text('Copy selection')),
                const PopupMenuItem(value: 'bigger', child: Text('Larger text')),
                const PopupMenuItem(value: 'smaller', child: Text('Smaller text')),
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
                ),
              ),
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
