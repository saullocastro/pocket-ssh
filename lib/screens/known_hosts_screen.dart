import 'package:material_ui/material_ui.dart';

import '../services/store.dart';

/// Lists the host keys the user has accepted, so a stale one can be removed.
class KnownHostsScreen extends StatefulWidget {
  const KnownHostsScreen({super.key});

  @override
  State<KnownHostsScreen> createState() => _KnownHostsScreenState();
}

class _KnownHostsScreenState extends State<KnownHostsScreen> {
  List<String> _lines = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final text = await Store.loadKnownHosts();
    if (!mounted) return;
    setState(() {
      _lines = text
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('#'))
          .toList();
    });
  }

  Future<void> _remove(int i) async {
    setState(() => _lines.removeAt(i));
    await Store.saveKnownHosts(_lines.isEmpty ? '' : '${_lines.join('\n')}\n');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Trusted host keys')),
      body: _lines.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No host keys saved yet. You are asked to trust a server\'s '
                  'key the first time you connect to it.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              itemCount: _lines.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final parts = _lines[i].split(' ');
                final host = parts.isNotEmpty ? parts[0] : '?';
                final type = parts.length > 1 ? parts[1] : '';
                return ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text(host),
                  subtitle: Text(type),
                  trailing: IconButton(
                    tooltip: 'Forget',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _remove(i),
                  ),
                );
              },
            ),
    );
  }
}
