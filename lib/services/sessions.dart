import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../models/host.dart';

/// Where a session's connection stands, as the lists of sessions show it.
enum SessionStatus { connecting, connected, reconnecting, closed }

/// One terminal session the user opened. It stays open, connection and
/// all, while the user looks at the host list or another session, until it
/// is closed.
class OpenSession {
  OpenSession._(this.owner, this.id, this._host, {required this.openFiles, required this.again});

  final Sessions owner;
  final int id;
  Host _host;

  /// The host's settings as last saved: an edit made in the host list
  /// while the session is open applies from its next (re)connection.
  Host get host => _host;

  void updateHost(Host host) {
    if (identical(host, _host)) return;
    _host = host;
    owner._changed();
  }

  /// Open the file browser as soon as the first login works.
  final bool openFiles;

  /// Opened by the app itself, as it was open the last time.
  final bool again;

  /// The terminal screen's state, so the host list can ask it to open its
  /// files.
  final key = GlobalKey();

  String _title = '';
  SessionStatus _status = SessionStatus.connecting;
  bool _attention = false;
  bool _disconnected = false;

  /// The window title the program set, or the host's name.
  String get title => _title.isEmpty ? host.title : _title;
  SessionStatus get status => _status;

  /// The program rang the bell while the user wasn't looking at this
  /// session (Claude Code does when it waits for an answer).
  bool get attention => _attention;

  /// The user chose Disconnect, and hasn't connected again.
  bool get disconnected => _disconnected;

  bool get isShown => identical(owner.current, this);

  /// Called by the terminal screen when any of these change.
  void report({String? title, SessionStatus? status, bool? attention, bool? disconnected}) {
    var changed = false;
    if (disconnected != null && disconnected != _disconnected) {
      _disconnected = disconnected;
      changed = true;
    }
    if (title != null && title != _title) {
      _title = title;
      changed = true;
    }
    if (status != null && status != _status) {
      _status = status;
      changed = true;
    }
    if (attention != null && attention != _attention && !(attention && isShown)) {
      _attention = attention;
      changed = true;
    }
    if (changed) owner._changed();
  }

  void show() => owner.show(this);
  void close() => owner.close(this);
}

/// The sessions open at the same time, and which one is on screen (none:
/// the host list).
class Sessions extends ChangeNotifier {
  final _sessions = <OpenSession>[];
  OpenSession? _current;
  int _nextId = 1;

  List<OpenSession> get all => List.unmodifiable(_sessions);
  int get length => _sessions.length;
  bool get isEmpty => _sessions.isEmpty;

  /// The session on screen, or null for the host list.
  OpenSession? get current => _current;

  /// The open session for the saved host [hostId], if any.
  OpenSession? forHost(String hostId) {
    for (final s in _sessions) {
      if (s.host.id == hostId) return s;
    }
    return null;
  }

  /// Opens a new session to [host] and shows it.
  OpenSession open(Host host, {bool openFiles = false, bool again = false}) {
    final session = OpenSession._(this, _nextId++, host, openFiles: openFiles, again: again);
    _sessions.add(session);
    _current = session;
    notifyListeners();
    return session;
  }

  void show(OpenSession session) {
    if (!_sessions.contains(session)) return;
    session._attention = false;
    if (identical(_current, session)) {
      notifyListeners();
      return;
    }
    _current = session;
    notifyListeners();
  }

  /// Back to the host list; the sessions stay open.
  void showList() {
    if (_current == null) return;
    _current = null;
    notifyListeners();
  }

  /// Ends [session] (its screen closes the connection) and shows the host
  /// list if it was on screen.
  void close(OpenSession session) {
    if (!_sessions.remove(session)) return;
    if (identical(_current, session)) _current = null;
    notifyListeners();
  }

  /// Ends every session.
  void closeAll() {
    if (_sessions.isEmpty) return;
    _sessions.clear();
    _current = null;
    notifyListeners();
  }

  bool _notifyPending = false;
  bool _disposed = false;

  /// A session reported a change. A screen may report while the screens
  /// are being built (a new session connects from its initState): then the
  /// lists hear of it right after this frame.
  void _changed() {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase != SchedulerPhase.persistentCallbacks && phase != SchedulerPhase.midFrameMicrotasks) {
      notifyListeners();
      return;
    }
    if (_notifyPending) return;
    _notifyPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _notifyPending = false;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Gives the screens below it the open [Sessions].
class SessionsScope extends InheritedNotifier<Sessions> {
  const SessionsScope({super.key, required Sessions sessions, required super.child}) : super(notifier: sessions);

  /// The sessions, rebuilding [context] when they change; null outside a
  /// [SessionsScope].
  static Sessions? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SessionsScope>()?.notifier;
}
