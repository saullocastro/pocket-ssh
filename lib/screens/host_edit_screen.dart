import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/host.dart';
import '../services/keys.dart';

class HostEditScreen extends StatefulWidget {
  const HostEditScreen({super.key, this.host});

  final Host? host;

  @override
  State<HostEditScreen> createState() => _HostEditScreenState();
}

class _HostEditScreenState extends State<HostEditScreen> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.host?.label ?? '');
  late final _hostname = TextEditingController(text: widget.host?.hostname ?? '');
  late final _port = TextEditingController(text: '${widget.host?.port ?? 22}');
  late final _username = TextEditingController(text: widget.host?.username ?? '');
  late final _password = TextEditingController(text: widget.host?.password ?? '');
  late final _key = TextEditingController(text: widget.host?.privateKey ?? '');
  late final _passphrase = TextEditingController(text: widget.host?.passphrase ?? '');
  late final _startup = TextEditingController(text: widget.host?.startupCommand ?? '');
  late bool _autoReconnect = widget.host?.autoReconnect ?? true;
  late bool _keepScreenOn = widget.host?.keepScreenOn ?? false;

  late AuthMethod _auth = widget.host?.auth ?? AuthMethod.password;
  late bool _savePassword = widget.host?.password != null;
  bool _showPassword = false;

  @override
  void dispose() {
    for (final c in [_label, _hostname, _port, _username, _password, _key, _passphrase, _startup]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _save() {
    if (!_form.currentState!.validate()) return;
    final host = Host(
      id: widget.host?.id,
      label: _label.text.trim(),
      hostname: _hostname.text.trim(),
      port: int.parse(_port.text.trim()),
      username: _username.text.trim(),
      auth: _auth,
      password: _auth == AuthMethod.password && _savePassword ? _password.text : null,
      // Keep the key even when password login is chosen: a generated key
      // can't be made again once its public half is on a server.
      privateKey: _key.text.trim().isEmpty ? null : _key.text.trim(),
      passphrase: _passphrase.text.isNotEmpty ? _passphrase.text : null,
      startupCommand: _startup.text.trim(),
      autoReconnect: _autoReconnect,
      keepScreenOn: _keepScreenOn,
    );
    Navigator.pop(context, host);
  }

  Future<void> _generateKey() async {
    if (_key.text.trim().isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace key?'),
          content: const Text('The private key in the field will be replaced by a new one.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace')),
          ],
        ),
      );
      if (ok != true) return;
    }
    final user = _username.text.trim().isEmpty ? 'me' : _username.text.trim();
    final key = generateEd25519(comment: '$user@pocket-ssh');
    setState(() {
      _key.text = key.privatePem;
      _passphrase.clear();
    });
    await _showPublicKey(key.publicLine);
  }

  Future<void> _copyPublicKey() async {
    try {
      final line = publicLineFromPem(
        _key.text.trim(),
        _passphrase.text.isEmpty ? null : _passphrase.text,
      );
      await _showPublicKey(line);
    } catch (e) {
      _snack('Could not read the private key (wrong passphrase or format?)');
    }
  }

  Future<void> _showPublicKey(String line) async {
    await Clipboard.setData(ClipboardData(text: line));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Public key copied'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Add this line to ~/.ssh/authorized_keys on the server:'),
            const SizedBox(height: 12),
            SelectableText(line, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.host == null ? 'New host' : 'Edit host'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _label,
              decoration: const InputDecoration(
                labelText: 'Name (optional)',
                hintText: 'Home server',
                border: OutlineInputBorder(),
              ),
            ),
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _hostname,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Host name or IP',
                      hintText: '192.168.1.10',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _port,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Port',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final p = int.tryParse(v ?? '');
                      return (p == null || p < 1 || p > 65535) ? '1–65535' : null;
                    },
                  ),
                ),
              ],
            ),
            gap,
            TextFormField(
              controller: _username,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Username',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            gap,
            TextFormField(
              controller: _startup,
              autocorrect: false,
              enableSuggestions: false,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: const InputDecoration(
                labelText: 'Startup command (optional)',
                hintText: 'zellij attach --create main',
                helperText: 'Typed into the shell right after login',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final (label, cmd) in const [
                  ('zellij', 'zellij attach --create main'),
                  ('tmux', 'tmux new-session -A -s main'),
                  ('screen', 'screen -xRR main'),
                ])
                  ActionChip(
                    label: Text(label),
                    onPressed: () => setState(() => _startup.text = cmd),
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reconnect automatically'),
              subtitle: const Text('After the connection drops, and when you come back to the app'),
              value: _autoReconnect,
              onChanged: (v) => setState(() => _autoReconnect = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Keep screen on'),
              subtitle: const Text('While the session is open and the app is in front'),
              value: _keepScreenOn,
              onChanged: (v) => setState(() => _keepScreenOn = v),
            ),
            const SizedBox(height: 8),
            SegmentedButton<AuthMethod>(
              segments: const [
                ButtonSegment(value: AuthMethod.password, label: Text('Password'), icon: Icon(Icons.password)),
                ButtonSegment(value: AuthMethod.key, label: Text('Private key'), icon: Icon(Icons.key)),
              ],
              selected: {_auth},
              onSelectionChanged: (s) => setState(() => _auth = s.first),
            ),
            gap,
            if (_auth == AuthMethod.password) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Save password on this device'),
                subtitle: const Text('Off: you are asked each time you connect'),
                value: _savePassword,
                onChanged: (v) => setState(() => _savePassword = v),
              ),
              if (_key.text.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    'A private key is also saved for this host. To change or '
                    'remove it, choose Private key.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (_savePassword)
                TextFormField(
                  controller: _password,
                  obscureText: !_showPassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                ),
            ] else ...[
              TextFormField(
                controller: _key,
                onChanged: (_) => setState(() {}),
                minLines: 4,
                maxLines: 8,
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                decoration: const InputDecoration(
                  labelText: 'Private key',
                  hintText: '-----BEGIN OPENSSH PRIVATE KEY-----\n...',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (_auth == AuthMethod.key && (v == null || v.trim().isEmpty))
                    ? 'Paste a private key or generate one'
                    : null,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _generateKey,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Generate new key'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _key.text.trim().isEmpty ? null : _copyPublicKey,
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy public key'),
                  ),
                ],
              ),
              gap,
              TextFormField(
                controller: _passphrase,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Key passphrase (optional)',
                  helperText: 'Leave empty to be asked when needed',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
