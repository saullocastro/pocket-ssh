import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/sessions.dart';
import 'host_list_screen.dart';
import 'terminal_screen.dart';

/// The host list and every open terminal session. The sessions all stay
/// alive (connected, reconnecting, scrollback and all) while one of them or
/// the host list is on screen; back from a session goes to the list.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.sessions});

  /// For tests; the app makes its own.
  final Sessions? sessions;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final Sessions _sessions = widget.sessions ?? Sessions();

  @override
  void initState() {
    super.initState();
    _sessions.addListener(_changed);
  }

  @override
  void dispose() {
    _sessions.removeListener(_changed);
    if (widget.sessions == null) _sessions.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _onBack() async {
    if (_sessions.current != null) {
      _sessions.showList();
      return;
    }
    // Leaving the app from the list would end every open session.
    final n = _sessions.length;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Close the open sessions?'),
        content: Text(
          '${n == 1 ? 'One session is' : '$n sessions are'} open. Leaving Pocket SSH with Back closes '
          '${n == 1 ? 'it' : 'them'}. To keep ${n == 1 ? 'it' : 'them'} open, switch apps with Home instead.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Close and leave')),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    _sessions.closeAll();
    await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final sessions = _sessions.all;
    final current = _sessions.current;
    final media = MediaQuery.of(context);
    return SessionsScope(
      sessions: _sessions,
      child: PopScope(
        canPop: _sessions.isEmpty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _onBack();
        },
        child: IndexedStack(
          index: current == null ? 0 : 1 + sessions.indexOf(current),
          children: [
            const HostListScreen(),
            for (final s in sessions)
              // A session in the background keeps its full size when the
              // keyboard opens over another one, so its program isn't
              // resized (and redrawn over the network) for nothing.
              MediaQuery(
                key: ValueKey(s.id),
                data: identical(s, current) ? media : _withoutKeyboard(media),
                // Its own messages: they stay with it, not on the list or
                // another session.
                child: ScaffoldMessenger(
                  child: TerminalScreen(
                    key: s.key,
                    host: s.host,
                    openFiles: s.openFiles,
                    session: s,
                    active: identical(s, current),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The screen as it is with the keyboard closed. While the keyboard is up
  /// the system's bottom padding (the home indicator, a 3-button bar) is
  /// taken out of [MediaQueryData.padding] too, so that has to come back.
  static MediaQueryData _withoutKeyboard(MediaQueryData media) => media.copyWith(
        viewInsets: EdgeInsets.zero,
        padding: media.padding.copyWith(bottom: media.viewPadding.bottom),
      );
}
