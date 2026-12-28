import 'package:material_ui/material_ui.dart';

import '../models/host.dart';
import '../version.dart';
import '../services/sessions.dart';
import '../services/store.dart';
import '../widgets/empty_state.dart';
import 'host_edit_screen.dart';
import 'known_hosts_screen.dart';
import 'terminal_screen.dart';

class HostListScreen extends StatefulWidget {
  const HostListScreen({super.key});

  @override
  State<HostListScreen> createState() => _HostListScreenState();
}

class _HostListScreenState extends State<HostListScreen> {
  List<Host> _hosts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    Store.hostChanged.addListener(_load);
  }

  @override
  void dispose() {
    Store.hostChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final hosts = await Store.loadHosts();
      if (mounted) setState(() => _hosts = hosts);
    } catch (e) {
      _snack('Could not read saved hosts: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Changes the saved hosts with [change], read afresh: a session open
  /// with one may have changed it (Keep screen on).
  /// Whether that worked.
  Future<bool> _change(void Function(List<Host> hosts) change) async {
    try {
      final hosts = await Store.loadHosts();
      change(hosts);
      await Store.saveHosts(hosts);
      if (mounted) setState(() => _hosts = hosts);
      return true;
    } catch (e) {
      _snack('Could not save the hosts: $e');
      return false;
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _addOrEdit([Host? existing]) async {
    if (existing != null) {
      try {
        final id = existing.id;
        existing = (await Store.loadHosts()).where((h) => h.id == id).firstOrNull ?? existing;
      } catch (_) {} // as it is here, then
      if (!mounted) return;
    }
    final result = await Navigator.of(context).push<Host>(
      MaterialPageRoute(builder: (_) => HostEditScreen(host: existing)),
    );
    if (result == null) return;
    if (mounted) SessionsScope.maybeOf(context)?.forHost(result.id)?.updateHost(result);
    await _change((hosts) {
      final i = hosts.indexWhere((h) => h.id == result.id);
      if (i >= 0) {
        hosts[i] = result;
      } else {
        hosts.add(result);
      }
    });
    // What failed before says nothing about the new way.
    if (existing != null && !existing.logsInAs(result)) {
      await Store.forgetFailedLogins(result.id).catchError((Object _) {});
    }
  }

  Future<void> _delete(Host host) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete host?'),
        content: Text('"${host.title}" and its saved password or key will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    if (await _change((hosts) => hosts.removeWhere((h) => h.id == host.id))) await Store.forget(host.id);
  }

  Future<void> _duplicate(Host host) async {
    final copy = host.copy(id: DateTime.now().microsecondsSinceEpoch.toString())
      ..label = '${host.title} (copy)';
    await _change((hosts) => hosts.add(copy));
  }

  /// Opens a session to [host], or goes back to the one already open (a
  /// second session to the same host would only attach to the same
  /// zellij or tmux session again). With [files], its file browser too.
  void _connect(Host host, {bool files = false}) {
    final sessions = SessionsScope.maybeOf(context);
    if (sessions == null) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TerminalScreen(host: host, openFiles: files)),
      );
      return;
    }
    final open = sessions.forHost(host.id);
    if (open == null) {
      sessions.open(host, openFiles: files);
      return;
    }
    if (files) {
      open.show();
      (open.key.currentState as TerminalScreenState?)?.openFiles();
    } else {
      _showSession(open);
    }
  }

  /// Goes to [session]; if it is disconnected, connects it again.
  void _showSession(OpenSession session) {
    session.show();
    (session.key.currentState as TerminalScreenState?)?.reconnect();
  }

  Future<void> _close(OpenSession session) async {
    if (session.status != SessionStatus.closed) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Close this session?'),
          content: Text('The connection to ${session.host.hostname} will be closed.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Close')),
          ],
        ),
      );
      if (ok != true) return;
    }
    session.close();
  }

  /// The sessions open right now, above the saved hosts.
  List<Widget> _openSessions(Sessions? sessions) {
    if (sessions == null || sessions.isEmpty) return const [];
    return [
      const _SectionHeader('Open sessions'),
      for (final s in sessions.all)
        SessionTile(
          session: s,
          onTap: () => _showSession(s),
          trailing: IconButton(
            tooltip: 'Close session',
            icon: const Icon(Icons.close),
            onPressed: () => _close(s),
          ),
        ),
      const Divider(height: 1),
      if (_hosts.isNotEmpty) const _SectionHeader('Hosts'),
    ];
  }

  Future<void> _quickConnect() async {
    final controller = TextEditingController();
    String? error;
    final host = await showDialog<Host>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void submit() {
            final h = Host.parseQuick(controller.text);
            if (h == null) {
              setLocal(() => error = 'Use the form user@host or user@host:port');
            } else {
              Navigator.pop(ctx, h);
            }
          }

          return AlertDialog(
            title: const Text('Quick connect'),
            content: TextField(
              controller: controller,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                hintText: 'user@host:22',
                errorText: error,
              ),
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(onPressed: submit, child: const Text('Connect')),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (host != null) _connect(host);
  }

  @override
  Widget build(BuildContext context) {
    final sessions = SessionsScope.maybeOf(context);
    final open = _openSessions(sessions);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pocket SSH'),
        actions: [
          IconButton(
            tooltip: 'Quick connect',
            icon: const Icon(Icons.bolt),
            onPressed: _quickConnect,
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'known') {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const KnownHostsScreen()),
                );
              } else if (v == 'about') {
                showAboutDialog(
                  context: context,
                  applicationName: 'Pocket SSH',
                  applicationVersion: appVersion,
                  applicationLegalese: 'BSD 3-Clause License',
                  children: const [
                    SizedBox(height: 12),
                    Text('A free SSH terminal. Hosts, passwords and keys are '
                        'stored only on this device, in its secure storage.'),
                    SizedBox(height: 12),
                    Text('Implementation by Claude (Anthropic). Conceptualisation '
                        'and requirements definition by Saullo G. P. Castro.'),
                  ],
                );
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'known', child: Text('Trusted host keys')),
              PopupMenuItem(value: 'about', child: Text('About')),
            ],
          ),
        ],
      ),
      floatingActionButton: _hosts.isEmpty && open.isEmpty
          ? null
          : FloatingActionButton.extended(
              // The list stays laid out under the open sessions: its button
              // must not fly over a terminal when a page there closes.
              heroTag: null,
              onPressed: () => _addOrEdit(),
              icon: const Icon(Icons.add),
              label: const Text('Add host'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _hosts.isEmpty && open.isEmpty
              ? _empty()
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: open.length + _hosts.length,
                  separatorBuilder: (_, i) => i < open.length ? const SizedBox.shrink() : const Divider(height: 1),
                  itemBuilder: (_, i) {
                    if (i < open.length) return open[i];
                    final h = _hosts[i - open.length];
                    final session = sessions?.forHost(h.id);
                    return ListTile(
                      leading: CircleAvatar(
                        child: Icon(h.auth == AuthMethod.key ? Icons.key : Icons.terminal),
                      ),
                      title: Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        session == null ? h.address : '${h.address} · open',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _connect(h),
                      onLongPress: () => _addOrEdit(h),
                      trailing: PopupMenuButton<String>(
                        tooltip: 'More',
                        onSelected: (v) {
                          switch (v) {
                            case 'files':
                              _connect(h, files: true);
                            case 'edit':
                              _addOrEdit(h);
                            case 'dup':
                              _duplicate(h);
                            case 'del':
                              _delete(h);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'files', child: Text('Files (SFTP)')),
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'dup', child: Text('Duplicate')),
                          PopupMenuItem(value: 'del', child: Text('Delete')),
                        ],
                      ),
                    );
                  },
                ),
    );
  }

  Widget _empty() => EmptyState(
        icon: Icons.terminal,
        title: 'No saved hosts yet',
        message: 'Save a server\'s address and login to connect with one tap, '
            'or connect once without saving.',
        actions: [
          FilledButton.icon(
            onPressed: () => _addOrEdit(),
            icon: const Icon(Icons.add),
            label: const Text('Add host'),
          ),
          OutlinedButton.icon(
            onPressed: _quickConnect,
            icon: const Icon(Icons.bolt),
            label: const Text('Quick connect'),
          ),
        ],
      );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary),
        ),
      );
}
