import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/attachments.dart';
import '../services/sessions.dart';
import '../services/store.dart';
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

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late final Sessions _sessions = widget.sessions ?? Sessions();

  @override
  void initState() {
    super.initState();
    _sessions.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    PickedCopies.clear(); // left by an app that was closed meanwhile
    _reopen();
  }

  /// The sessions as last saved, once those of the last time have been read.
  String? _saved;

  /// Opens the sessions that were open when the system closed the app (it
  /// does, to have room for others), and shows the one that was on screen:
  /// with a startup command, back in the same zellij session. Those closed
  /// or disconnected by the user stay so.
  ///
  /// Not if the app ended right after it did this the last time: whatever a
  /// session shows could then end it at each start, with no way out.
  Future<void> _reopen() async {
    var read = false;
    try {
      final last = await Store.openSessions();
      if (last.ids.isNotEmpty && await Store.reopening()) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('The sessions were not opened again: the app ended right after it did that last time.'),
          duration: Duration(seconds: 6),
        ));
      } else if (last.ids.isNotEmpty) {
        await Store.setReopening(true);
        if (!mounted) return;
        _reopened = Timer(const Duration(seconds: 10), _reopenedWell);
        final hosts = {for (final h in await Store.loadHosts()) h.id: h};
        if (!mounted) return;
        final before = _sessions.current; // opened by hand meanwhile
        final touched = !_sessions.isEmpty;
        OpenSession? shown;
        for (final id in last.ids) {
          final host = hosts[id];
          if (host == null || _sessions.forHost(id) != null) continue;
          final s = _sessions.open(host, again: true);
          if (id == last.current) shown = s;
        }
        final show = touched ? before : shown;
        show == null ? _sessions.showList() : _sessions.show(show);
      }
      read = true;
    } catch (_) {
      // Then the list of hosts, as ever.
    }
    if (!mounted) return;
    if (_reopened == null) Store.setReopening(false).catchError((Object _) {});
    // What couldn't be read stays, until a session is opened: it may work
    // the next time.
    _saved = read ? '' : _open;
    _saveOpen();
  }

  Timer? _reopened;

  void _reopenedWell() {
    if (_reopened == null) return;
    _reopened!.cancel();
    _reopened = null;
    Store.setReopening(false).catchError((Object _) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user leaves it, so it does run.
    if (state == AppLifecycleState.paused) _reopenedWell();
  }

  List<String> get _openIds => [
        for (final s in _sessions.all)
          if (!s.disconnected) s.host.id,
      ];
  String get _open => '$_openIds ${_sessions.current?.host.id}';

  /// Keeps which sessions are open, for [_reopen].
  void _saveOpen() {
    final now = _open;
    if (_saved == null || now == _saved) return;
    _saved = now;
    Store.setOpenSessions(_openIds, _sessions.current?.host.id).catchError((Object _) {});
  }

  @override
  void dispose() {
    _sessions.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    _reopenedWell();
    if (widget.sessions == null) _sessions.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() {});
    _saveOpen();
  }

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
