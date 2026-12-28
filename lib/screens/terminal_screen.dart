import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
// ignore: implementation_imports
import 'package:xterm/src/utils/unicode_v11.dart';
import 'package:xterm/xterm.dart';

import '../models/host.dart';
import '../services/attachments.dart';
import '../services/copied_text.dart';
import '../services/links.dart';
import '../services/remote_files.dart';
import '../services/sessions.dart';
import '../services/soft_keyboard.dart';
import '../services/store.dart';
import '../services/unreachable.dart';
import '../theme.dart';
import '../widgets/extra_keys.dart';
import '../widgets/touch_terminal.dart';
import 'sftp_screen.dart';

enum _Status { connecting, connected, closed }

enum _KeyChoice { cancel, once, save }

/// What the server is given, or asks for, during a login.
enum _Given { key, password, answer }

final _notThePassword = RegExp(r'one[- ]?time|\b(otp|oath|code|token|verification|new|retype|repeat)\b', caseSensitive: false);

/// Whether a server's own question asks for the account's password, which
/// may be sent if it is known: not for a one-time or a new one. (The name in
/// "Password for me@code.example.org:" says nothing of that.)
bool asksPassword(String prompt) =>
    prompt.toLowerCase().contains('password') && !_notThePassword.hasMatch(prompt.replaceAll(RegExp(r'\S+@\S+'), ''));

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

/// The connection's socket, telling [onData] whenever something arrives
/// from the server (output, file data, replies to pings).
class _WatchedSocket implements SSHSocket {
  _WatchedSocket(this._inner, this.onData);

  final SSHSocket _inner;
  final void Function() onData;

  @override
  late final Stream<Uint8List> stream = _inner.stream.map((data) {
    onData();
    return data;
  });

  @override
  StreamSink<List<int>> get sink => _inner.sink;

  @override
  Future<void> get done => _inner.done;

  @override
  Future<void> close() => _inner.close();

  @override
  void destroy() => _inner.destroy();

  @override
  Future<void> flush() => _inner.flush();
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// The connection was taken, but no SSH server greeted.
class _NoGreeting implements Exception {
  const _NoGreeting(this.message);

  final String message;
}

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({
    super.key,
    required this.host,
    this.openFiles = false,
    this.session,
    this.active = true,
  });

  final Host host;

  /// Open the file browser as soon as the first login works.
  final bool openFiles;

  /// The session this screen is, among those open at the same time; null
  /// for a screen of its own (then Back disconnects and closes it).
  final OpenSession? session;

  /// Whether this session is the one on screen. The others stay connected
  /// in the background, without the keyboard, the focus or messages.
  final bool active;

  @override
  State<TerminalScreen> createState() => TerminalScreenState();
}

class TerminalScreenState extends State<TerminalScreen> with WidgetsBindingObserver {
  /// The sessions whose screen should stay on. The platform's flag is on
  /// while any of them wants it, so one session closing doesn't let the
  /// screen sleep while another needs it on.
  static final _wakelockVotes = <TerminalScreenState>{};
  static bool _wakelockPlatform = false;

  final _terminal = Terminal(maxLines: 10000, mouseHandler: TouchWheelMouseHandler());
  // Taps reach programs as mouse clicks through TouchTerminal, which waits
  // until a touch is certainly a tap; xterm's own handling would click at
  // the start of a swipe.
  final _controller = TerminalController(pointerInputs: const PointerInputs.none());
  final _focus = FocusNode(debugLabel: 'terminal');
  final _viewKey = GlobalKey<TerminalViewState>();
  final _touchKey = GlobalKey<TouchTerminalState>();

  SSHClient? _client;
  SSHSession? _session;
  _Status _status = _Status.connecting;
  late String _title = widget.host.title;
  double _fontSize = 14;
  int _columns = 0; // at least this many columns (pan sideways); 0 fits
  bool _ctrl = false;
  bool _alt = false;

  /// Whether the terminal has the on-screen keyboard. Only the Keyboard
  /// button turns this on; while it is off, the terminal listens to
  /// hardware keys only, so no tap, swipe, connect or focus change can
  /// bring the keyboard up.
  bool _softKeyboard = false;

  /// Whether the on-screen keyboard may suggest words and take swipes in
  /// the terminal; the same for all sessions. Off on an iPhone unless asked
  /// for: there it comes with autocorrection, which changes commands.
  static bool _suggestions = _suggestionsDefault;
  static bool get _suggestionsDefault => defaultTargetPlatform != TargetPlatform.iOS;

  /// The program is asking for a password (see [isPasswordPrompt]).
  bool _atPassword = false;
  Timer? _passwordTimer;
  double _bottomInset = 0;
  Timer? _insetTimer;
  bool _tapHintShown = false;
  bool _swipeHintShown = false;

  /// Each connection attempt gets a number, so callbacks from an older
  /// connection are ignored after a reconnect or disconnect.
  int _generation = 0;

  /// Whether the password known at the start of this login (saved, or typed
  /// earlier) was sent: after that, one is always asked for.
  bool _knownPasswordTried = false;

  /// What the server was given in the current step of this login: what it
  /// refuses, if it does. More than one thing if it asked for a password and
  /// a code in one go, as it doesn't say which of them was wrong.
  final _given = <_Given>{};
  int _passwordsSent = 0;
  final _answered = <String>{}; // its own questions, in this go
  bool _questionCancelled = false;

  /// Password typed in this session, reused when reconnecting, unless the
  /// server refused it.
  String? _typedPassword;
  String? _typedPassphrase;

  /// The question dialog (password, passphrase, host key) on screen, or
  /// pushed and not built yet while the app is in the background: taken
  /// away when its connection attempt ends.
  Route<Object?>? _questionRoute;

  /// Shows a question dialog as [showDialog] does, keeping hold of its
  /// route for [_onClosed].
  Future<T?> _showQuestion<T>(WidgetBuilder builder) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<T>(
      context: context,
      builder: builder,
      barrierDismissible: false,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
    );
    _questionRoute = route;
    try {
      return await navigator.push(route);
    } finally {
      if (identical(_questionRoute, route)) _questionRoute = null;
    }
  }

  // Auto-reconnect state.
  bool _loggedInOnce = false; // a login worked on this screen, so retrying makes sense
  bool _userClosed = false; // the user chose Disconnect
  bool _visible = true; // resumed, or inactive but on screen (split screen)
  int _retries = 0;
  Timer? _retryTimer;
  DateTime? _retryAt; // shown as a countdown in the app bar
  Timer? _countdown;
  static const _retryDelays = [2, 4, 8, 15, 30, 30];

  // Compose bar: a normal text field (autocorrect, dictation) whose text is
  // sent to the terminal as one paste, then Enter.
  bool _composeOpen = false;

  // Keep the screen on (per-host option, also switchable from the menu).
  late bool _keepScreenOn = widget.host.keepScreenOn;

  final _compose = TextEditingController();

  /// Files picked in the compose bar, on their way to the server.
  late final _attachments = Attachments(
    client: () => _status == _Status.connected ? _client : null,
    onUploaded: _insertPath,
    onStart: _transferStarted,
    onEnd: _transferEnded,
    onSuspect: () {
      if (_status == _Status.connected && _allTransfers == 0) _checkAlive('The server stopped answering.');
    },
  );

  /// Links the program put behind text.
  final _hiddenLinks = HiddenLinks();
  final _composeFocus = FocusNode();

  Host get h => widget.host;

  /// The host as it was when the current connection attempt began. An edit
  /// in the host list applies from the next attempt: the one under way
  /// keeps checking and saving the host key, and logging in, for the
  /// server it is connected to.
  late Host _attempt = widget.host;

  @override
  void initState() {
    super.initState();
    _terminal.onOutput = _onInput;
    _terminal.addListener(_lookForPassword);
    _terminal.onPrivateOSC = (code, args) {
      if (code == '8') _hiddenLinks.add(args);
      if (code == '52') _programCopies(args);
    };
    _terminal.onResize = (w, ht, pw, ph) {
      try {
        _session?.resizeTerminal(w, ht, pw, ph);
      } catch (_) {}
      // The app bar shows the width of a terminal wider than the screen.
      if (_columns > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      }
    };
    _terminal.onTitleChange = (t) {
      if (!mounted) return;
      setState(() => _title = t.trim().isEmpty ? h.title : t.trim());
      _report();
    };
    // Programs ring the bell when they want attention (Claude Code can be set
    // to do this when it is waiting for you). In a session that isn't on
    // screen, the lists of sessions also mark it.
    _terminal.onBell = () {
      HapticFeedback.vibrate();
      if (!widget.active) {
        _questionMarked = false; // the mark is the bell's too now
        widget.session?.report(attention: true);
      }
    };
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(_onTerminalFocus);
    SoftKeyboard.visible.addListener(_onKeyboardVisible);
    _composeFocus.addListener(_onComposeFocus);
    _compose.addListener(_draftChanged);
    _loadPrefs();
    widget.session?.again ?? false ? _connectAgain() : _connect();
  }

  /// The app was started again with this session open: connects, unless the
  /// last login failed. Servers ban who fails to log in again and again, and
  /// Android may close the app many times a day.
  Future<void> _connectAgain() async {
    final gen = _generation;
    ({bool refused, int cuts, DateTime at})? failed;
    try {
      failed = await Store.failedLogins(h.id);
    } catch (_) {
      // Then as ever.
    }
    if (!mounted || gen != _generation) return;
    if (failed != null && !failed.refused) {
      _cuts = failed.cuts;
      _cutAt = failed.at;
    }
    if (failed == null || (!failed.refused && !_turnedAway)) return _connect();
    setState(() => _status = _Status.closed);
    _say('The last login to ${h.title} was not completed. Servers may ban who tries again and again, so the app leaves it to you to try once more.');
    _say('Press Enter or tap ⟳ to connect.');
    _report();
    _syncWakelock();
  }

  /// Whether this attempt got as far as the login, with something to log in
  /// with.
  bool _loginBegan = false;
  bool get _offered => _loginBegan && (_offersKey || _passwordsSent > 0 || _answered.isNotEmpty);
  bool _offersKey = false;

  /// How many logins in a row ended with a cut connection, and when the last
  /// one did. Once or twice, that is the network's doing; a server may turn
  /// someone away like that too.
  int _cuts = 0;
  DateTime? _cutAt;
  static const _mostCuts = 3;

  /// Three such cuts may still be a bad network: after a while, coming back
  /// to the app is worth one more try.
  static const _cutsCountFor = Duration(hours: 1);
  bool get _cutLately => _cutAt != null && debugNow().difference(_cutAt!).abs() < _cutsCountFor;
  bool get _turnedAway => _cuts >= _mostCuts && _cutLately;

  void _countCut() {
    // Those of long ago have nothing to do with it.
    if (_cuts < _mostCuts && !_cutLately) _cuts = 0;
    _cuts++;
    final at = _cutAt = debugNow();
    final n = _cuts;
    _note((id) => Store.noteCutLogins(id, n, at));
  }

  /// Also as soon as the server asks for something after a refusal: the app
  /// may be closed while the question waits.
  void _noteRefused() => _note(Store.noteRefusedLogin);

  /// One after the other: the last one counts.
  Future<void> _noted = Future.value();
  void _note(Future<void> Function(String id) what) {
    // Of the host as it was before it was edited.
    if (!_attempt.logsInAs(h)) return;
    final id = h.id;
    _noted = _noted.then((_) => what(id)).catchError((Object _) {});
  }

  Future<void> _loadPrefs() async {
    final size = double.tryParse(await Store.pref('font_${h.id}') ?? '');
    final columns = int.tryParse(await Store.pref('columns_${h.id}') ?? '');
    final compose = await Store.pref('compose_open');
    final suggestions = await Store.pref('suggestions');
    _tapHintShown = await Store.pref('keyboard_hint') == 'true';
    final draft = await Store.draft(h.id);
    if (!mounted) return;
    setState(() {
      if (size != null) _fontSize = size;
      if (columns != null) _columns = columns;
      _composeOpen = compose == 'true';
      _suggestions = suggestions == null ? _suggestionsDefault : suggestions == 'true';
      final parts = [
        for (final s in [draft.unsent, draft.text, _compose.text]) // the last: begun while it was read
          if (s.trim().isNotEmpty) s,
      ];
      if (draft.unsent.isNotEmpty || draft.text.isNotEmpty) {
        _compose.text = parts.join('\n\n');
        _composeOpen = true;
      }
    });
    _draftSaved = draft;
    if (draft.unsent.isNotEmpty || draft.unsure) {
      _notice ??= 'This was closed before the server confirmed your message. '
          'It is back in the compose bar, in case it did not arrive.';
    }
    _draftChanged();
    _noticeSoon(); // above the compose bar, once that is there
  }

  // ------------------------------------------------------------------ draft

  /// That a message in the compose bar may have arrived already: said once
  /// this session is on screen, and kept with the draft until then.
  String? _notice;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _noticeSoon(); // the Files screen, or whatever covered this one, closed
  }

  void _noticeSoon() {
    if (_notice != null) WidgetsBinding.instance.addPostFrameCallback((_) => _showNotice());
  }

  void _showNotice() {
    final notice = _notice;
    if (notice == null || !mounted || !_onTop || !_visible) return;
    _notice = null;
    _snack(notice, seconds: 6);
    _draftChanged();
  }

  /// What is kept of the message being written, should the system close the
  /// app meanwhile; null until it has been read.
  Draft? _draftSaved;
  Timer? _draftTimer;
  Future<void> _draftWrites = Future.value();

  /// What would have to be written again: what is in the compose bar, and
  /// messages the server hasn't confirmed.
  Draft get _draft => (
        text: _compose.text,
        unsent: _unconfirmed.map((m) => m.text).join('\n\n'),
        unsure: _notice != null && _compose.text.trim().isNotEmpty,
      );

  void _draftChanged() {
    if (_draftSaved == null || _draft == _draftSaved) return;
    if (!_visible) return _saveDraft(); // there may be no later
    _draftTimer ??= Timer(const Duration(seconds: 1), _saveDraft);
  }

  void _saveDraft() {
    _draftTimer?.cancel();
    _draftTimer = null;
    final draft = _draft;
    if (_draftSaved == null || draft == _draftSaved) return;
    _draftSaved = draft;
    final id = h.id;
    _draftWrites = _draftWrites.then((_) => Store.setDraft(id, draft)).catchError((Object _) {});
  }

  /// Ctrl or Alt. The keyboard starts anew, or it would send the space after
  /// a word it completed together with the key they are for.
  void _toggleModifier(VoidCallback toggle) {
    _viewKey.currentState?.forgetTyped();
    setState(toggle);
  }

  void _toggleSuggestions() {
    setState(() => _suggestions = !_suggestions);
    Store.setPref('suggestions', '$_suggestions');
  }

  /// Turns the keyboard's suggestions off while a password is asked for.
  /// After the frame: the terminal can also change while being laid out. On
  /// again only once the prompt is gone for a while: when zellij draws, the
  /// cursor is elsewhere for a moment.
  void _lookForPassword() {
    if (_asksForPassword) {
      _passwordTimer?.cancel();
      _passwordTimer = null;
      if (_atPassword) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_atPassword && _asksForPassword) setState(() => _atPassword = true);
      });
    } else if (_atPassword) {
      _passwordTimer ??= Timer(const Duration(milliseconds: 500), () {
        _passwordTimer = null;
        if (mounted && _atPassword) setState(() => _atPassword = _asksForPassword);
      });
    }
  }

  bool get _asksForPassword {
    final text = textBeforeCursor(_terminal.buffer);
    if (!isPasswordPrompt(text)) return false;
    return _atPassword || !isOwnQuestion(text, _viewKey.currentState?.typedText ?? '');
  }

  void _setFontSize(double size) {
    setState(() => _fontSize = size.clamp(minFontSize, maxFontSize).toDouble());
    Store.setPref('font_${h.id}', '$_fontSize');
  }

  void _setColumns(int columns) {
    setState(() => _columns = columns);
    Store.setPref('columns_${h.id}', '$columns');
  }

  void _toggleCompose() {
    setState(() => _composeOpen = !_composeOpen);
    Store.setPref('compose_open', '$_composeOpen');
    if (_composeOpen) {
      // Opening the bar is asking to write: its text box takes the keyboard.
      _composeFocus.requestFocus();
    } else if (_composeFocus.hasFocus) {
      _composeFocus.unfocus();
      _focusTerminal();
    }
  }

  // --------------------------------------------------------------- keyboard

  /// The keyboard is up for the terminal or for the compose bar.
  bool get _keyboardOpen => _softKeyboard || _composeFocus.hasFocus;

  void _toggleKeyboard() => _keyboardOpen ? _hideKeyboard() : _showKeyboard();

  void _showKeyboard() {
    _insetTimer?.cancel(); // the one that closed is no matter any more
    setState(() => _softKeyboard = true);
    // The terminal takes keyboard input from the next frame on.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_softKeyboard) return;
      _focus.canRequestFocus = true;
      _viewKey.currentState?.requestKeyboard();
    });
  }

  void _hideKeyboard() {
    setState(() => _softKeyboard = false);
    if (_composeFocus.hasFocus) _composeFocus.unfocus();
    _focusTerminal();
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide').catchError((Object _) {});
  }

  /// Gives the terminal the focus for a hardware keyboard. While
  /// [_softKeyboard] is off this never opens the on-screen keyboard.
  void _focusTerminal() {
    _focus.canRequestFocus = true;
    if (!_focus.hasFocus) _focus.requestFocus();
  }

  /// Whether this session is on screen and no menu, dialog or other
  /// screen covers it.
  bool get _onTop => widget.active && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void didUpdateWidget(TerminalScreen old) {
    super.didUpdateWidget(old);
    if (!identical(old.host, widget.host)) {
      // Edited in the host list: [h] is the new host from now on (the next
      // reconnection uses its settings); the screen's own copies follow.
      if (_title == old.host.title) _title = widget.host.title;
      _keepScreenOn = widget.host.keepScreenOn;
      // A password typed for the old server or user is not for the new.
      // And a new saved one comes before one typed.
      if (!_sameLogin(old.host, widget.host) || old.host.password != widget.host.password) _typedPassword = null;
      if (old.host.privateKey != widget.host.privateKey) _typedPassphrase = null;
      if (!old.host.logsInAs(widget.host)) _cuts = 0;
      _syncWakelock();
      _report();
    }
    if (old.active == widget.active) return;
    if (widget.active) {
      // A question that waited for this session to be shown can be asked.
      _shown?.complete();
      _shown = null;
      // Taking the focus is allowed again (see [_leave]), even if a
      // question covers the terminal now.
      _focus.canRequestFocus = !_composeFocus.hasFocus;
      _composeFocus.canRequestFocus = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.active) return;
        // Files asked for from the list while this session was logging
        // in, in the background.
        // Shown again: the focus for a hardware keyboard (never the
        // on-screen one), unless the compose bar is being written in.
        if (_onTop && !_composeFocus.hasFocus) _focusTerminal();
        _showNotice();
        if (_filesAfterLogin && _status == _Status.connected && _onTop) {
          _filesAfterLogin = false;
          _openFiles(focusTerminal: true);
        }
      });
    } else {
      // Sent to the background: it loses the focus, and with it the
      // keyboard. The keyboard button must say so when it comes back.
      _softKeyboard = false;
      _ctrl = false;
      _alt = false;
    }
  }

  /// Lets go of the focus before this session is left from its own sheet.
  /// Closing the sheet hands the focus back to this screen (the terminal
  /// or the compose bar), before the switch is drawn, and that would
  /// reopen its keyboard for a moment. Allowed again when it is shown.
  void _leave() {
    _softKeyboard = false;
    _focus.canRequestFocus = false;
    _composeFocus.canRequestFocus = false;
  }

  /// Ends the wait of a question that was waiting for this session to be
  /// shown (its connection attempt is over), and its mark.
  void _dropQuestion() {
    final shown = _shown;
    if (shown == null) return;
    _shown = null;
    shown.complete();
    // Not a mark the bell made: the program may still be waiting for you.
    if (mounted && _questionMarked) widget.session?.report(attention: false);
    _questionMarked = false;
  }

  /// Connects again now, if not connected or connecting: as tapping the
  /// session or its host in a list asks. Asked for, so with the whole
  /// series of automatic retries ahead again.
  ///
  /// An attempt that has been connecting for a while ([_slowAttempt]) with
  /// no question waiting for you is given up for a new one: a server that
  /// stopped answering in the middle of the login.
  void reconnect() {
    if (_status == _Status.connected) return;
    if (_status == _Status.connecting && (!_slowAttempt || _questionsOpen > 0)) return;
    _retries = 0;
    _connect();
  }

  /// Questions (password, passphrase, host key…) open or waiting to be
  /// asked.
  int _questionsOpen = 0;

  /// How long a login may take, from the server's answer to the shell,
  /// not counting the time a question waits for you. A connection that
  /// dies quietly in the middle of it (a network handover, a server
  /// booting) would otherwise stay "connecting" for many minutes.
  static const _loginTimeout = Duration(seconds: 30);

  /// After this long connecting, ⟳, Enter or tapping the session start
  /// again.
  static const _slowAfter = Duration(seconds: 10);
  Timer? _loginWatchdog;
  Timer? _slowTimer;
  bool _slowAttempt = false;

  void _stopLoginTimers() {
    _loginWatchdog?.cancel();
    _loginWatchdog = null;
    _rewatchLogin = null;
    _slowTimer?.cancel();
    _slowTimer = null;
    _slowAttempt = false;
  }

  /// Starts the login timeout of the attempt under way afresh: once the
  /// last question is answered, the server gets the whole time again.
  void Function()? _rewatchLogin;

  void _watchLogin(int gen, SSHClient client, [Duration timeout = _loginTimeout]) {
    _rewatchLogin = () {
      if (gen == _generation && _status == _Status.connecting) _watchLogin(gen, client, timeout);
    };
    _loginWatchdog?.cancel();
    _loginWatchdog = Timer(timeout, () {
      if (gen != _generation || _status != _Status.connecting) return;
      // A question is waiting for you: the time is yours.
      if (_questionsOpen > 0) return _watchLogin(gen, client, timeout);
      _onClosed(
        gen,
        _heard == _heardBefore ? _silent(timeout) : 'The server did not finish the login in ${timeout.inSeconds} s.',
        error: true,
      );
      client.close();
    });
  }

  /// Logged in, the server may still take a while to open the session
  /// (login scripts, a slow systemd-logind): more time for that.
  static const _sessionTimeout = Duration(seconds: 60);

  void _startSlowTimer(int gen) {
    _slowTimer?.cancel();
    _slowAttempt = false;
    _slowTimer = Timer(_slowAfter, () {
      if (gen == _generation && mounted) setState(() => _slowAttempt = true);
    });
  }

  /// Whether the waiting mark on this session was made by a question (and
  /// goes when the question does) rather than by the bell.
  bool _questionMarked = false;

  /// Tells the lists of sessions how this one is doing.
  void _report() {
    final session = widget.session;
    if (session == null) return;
    session.report(
      title: _title,
      status: switch (_status) {
        _Status.connecting => SessionStatus.connecting,
        _Status.connected => SessionStatus.connected,
        _Status.closed => _retryAt != null ? SessionStatus.reconnecting : SessionStatus.closed,
      },
      disconnected: _userClosed,
    );
  }

  /// Opens the file browser, at once if connected, or else after the next
  /// login.
  void openFiles() {
    if (!widget.active) {
      // Being shown: opened once it is (see [didUpdateWidget]), after the
      // terminal has the focus to come back to.
      _filesAfterLogin = true;
      reconnect();
      return;
    }
    if (_status == _Status.connected) {
      _openFiles(focusTerminal: true);
    } else {
      _filesAfterLogin = true;
      reconnect();
    }
  }

  /// Ends the connection, as the menu's Disconnect does.
  void disconnect() => _disconnect();

  @visibleForTesting
  Terminal get terminal => _terminal;

  void _onTerminalFocus() {
    // The compose bar took the focus, and with it the keyboard. (A menu, a
    // dialog or the Files screen only borrow it: Flutter gives it back when
    // they close, and the keyboard with it, as it was.)
    if (!_focus.hasFocus && _softKeyboard && mounted && _onTop) setState(() => _softKeyboard = false);
  }

  void _onComposeFocus() {
    if (!mounted) return;
    // While the compose bar is being written in, touching the terminal (to
    // scroll back through the agent's answer, say) must not take its
    // focus, which would close the keyboard. Changed just after this focus
    // notification: changing it during one upsets Flutter's focus manager.
    scheduleMicrotask(() {
      if (mounted) _focus.canRequestFocus = !_composeFocus.hasFocus;
    });
    setState(() {
      if (_composeFocus.hasFocus) _softKeyboard = false;
    });
  }

  @override
  void didChangeMetrics() {
    final view = View.maybeOf(context);
    if (view == null) return;
    final inset = view.viewInsets.bottom;
    final was = _bottomInset;
    _bottomInset = inset;
    if (inset > 0) {
      _insetTimer?.cancel();
    } else if (was > 0) {
      // The keyboard went away: closed with the back gesture or its own
      // hide key. Wait a moment, as it also dips briefly when it switches
      // from one text box to another.
      _insetTimer?.cancel();
      _insetTimer = Timer(const Duration(milliseconds: 300), _onKeyboardGone);
    }
  }

  /// The same for a keyboard that floats, and so takes no room.
  void _onKeyboardVisible() {
    _insetTimer?.cancel();
    if (!SoftKeyboard.visible.value) {
      _insetTimer = Timer(const Duration(milliseconds: 300), _onKeyboardGone);
    }
  }

  void _onKeyboardGone() {
    // Not while something covers the terminal: that has its own keyboard.
    // Nor when it only takes no room any more, because it now floats.
    if (!mounted || _bottomInset > 0 || SoftKeyboard.visible.value || !_onTop) return;
    if (_softKeyboard) setState(() => _softKeyboard = false);
    if (_composeFocus.hasFocus) {
      _composeFocus.unfocus();
      _focusTerminal();
    }
  }

  /// The first tap on the terminal while the keyboard is hidden: users of
  /// 1.4 and earlier expect a tap to bring it up.
  void _onPlainTap() {
    if (_tapHintShown || _keyboardOpen) return;
    _tapHintShown = true;
    Store.setPref('keyboard_hint', 'true');
    _snack('The keyboard opens with the keyboard button at the top', seconds: 4);
  }

  void _onUnscrollableSwipe() {
    if (_swipeHintShown) return;
    _swipeHintShown = true;
    _snack(
      "This program doesn't scroll by swiping. Use PgUp and PgDn in the keys row, "
      'or turn on its mouse support (tmux: set -g mouse on).',
      seconds: 6,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasVisible = _visible;
    // Inactive: on screen with another app focused (split screen), or
    // passing between on and off screen.
    _visible = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (!_visible) {
      _saveDraft(); // the system may close the app without a word
      _retryTimer?.cancel();
      _attemptCheck?.cancel(); // armed again on coming back
      _uploadCheck?.cancel();
      _stopCountdown();
      _syncWakelock();
      return;
    }
    _showNotice();
    if (wasVisible && state != AppLifecycleState.resumed) {
      // Another app took the focus, this one still on screen (split
      // screen, the notification shade): nothing to pick up yet.
      _syncWakelock();
      return;
    }
    // Back on screen, or back in focus (from Control Center, the
    // notification shade, the app switcher, the other app in split
    // screen): the network may have changed meanwhile (the connection
    // dropped in the background, as iOS always does after a while; Wi-Fi
    // turned off). Pick up where we left off.
    // Left alone after the server cut several logins off: once more, now.
    if (_status == _Status.closed && _cuts >= _mostCuts && !_cutLately) _loggedInOnce = true;
    if (_status == _Status.closed && _canAutoReconnect) {
      // Now, not after a retry's countdown, nor never if they ran out.
      _retryTimer?.cancel();
      _stopCountdown();
      _retries = 0;
      _connect();
    } else if (_status == _Status.connecting && !wasVisible) {
      _checkAttempt();
    } else if (_status == _Status.connected && _allTransfers == 0 && _quickChecks == 0) {
      // (Also while the heartbeat's check runs: it takes longer to judge.)
      // Not during a file transfer (in any session: they share the link):
      // the ping would queue behind the file's data and time out on a slow
      // link, killing a healthy transfer. A dead connection makes the
      // transfer fail by itself.
      _checkAlive(wasVisible
          ? 'The server stopped answering.'
          : 'The connection was lost while the app was in the background.');
    } else if (_status == _Status.connected && _attachments.transfer != null && !wasVisible) {
      _checkUpload();
    }
    _syncWakelock();
  }

  /// Back on screen while a connection attempt is under way: one that
  /// started before the app went away may have hung there (the network
  /// changed meanwhile). If nothing comes from the server for a few seconds
  /// more, and it has been going for a while ([reconnect]'s rule), a new
  /// one. One that is only slow keeps hearing from the server.
  void _checkAttempt() {
    final gen = _generation;
    final heard = _heard;
    _attemptCheck?.cancel();
    // Once logged in, the server may well be quiet a while before the shell
    // opens: login scripts, a slow systemd-logind (which PAM gives 25 s).
    final silence = _attemptLoggedIn ? const Duration(seconds: 30) : const Duration(seconds: 5);
    _attemptCheck = Timer(silence, () {
      if (!mounted || !_visible || gen != _generation || _status != _Status.connecting || _heard != heard) return;
      reconnect();
    });
  }

  Timer? _attemptCheck;

  /// Back on screen while a file goes out. The server answers for each piece
  /// it gets, and the ping besides: if it says nothing at all for a while,
  /// the connection died meanwhile. (The upload starts again on the next one;
  /// one in the Files screen would not, so that gets more patience, see
  /// [_silentTicks].)
  void _checkUpload() {
    final gen = _generation;
    final heard = _heard;
    _client?.ping().ignore();
    _uploadCheck?.cancel();
    _uploadCheck = Timer(const Duration(seconds: 15), () {
      if (!mounted || !_visible || gen != _generation || _status != _Status.connected || _heard != heard) return;
      _client?.close();
      _retries = 0;
      _onClosed(gen, 'The connection was lost while the app was in the background.');
    });
  }

  Timer? _uploadCheck;

  /// Turns the platform's keep-screen-on flag on or off to match the
  /// current state. Called whenever the status, the app's foreground state
  /// or the option changes.
  void _syncWakelock() {
    // A file transfer keeps the screen on by itself, whatever the option,
    // so the phone locking doesn't stop it.
    final want = mounted &&
        (_transfers > 0 ||
            screenShouldStayOn(
              option: _keepScreenOn,
              visible: _visible,
              sessionOpen: _status != _Status.closed,
              reconnectPending: _retryTimer?.isActive ?? false,
            ));
    if (want) {
      _wakelockVotes.add(this);
    } else {
      _wakelockVotes.remove(this);
    }
    _applyWakelock();
  }

  static void _applyWakelock() {
    final on = _wakelockVotes.isNotEmpty;
    if (on == _wakelockPlatform) return;
    _wakelockPlatform = on;
    WakelockPlus.toggle(enable: on).catchError((Object _) {});
  }

  late bool _filesAfterLogin = widget.openFiles;
  int _transfers = 0; // file transfers running in the Files screen
  static int _allTransfers = 0; // the same, in every session

  /// Opens the Files screen. Flutter gives the focus back, when it is
  /// closed, to what had it in this screen. From the menu that is as it
  /// was (the compose bar, say). Opened by itself ([focusTerminal]: after
  /// the login, or on being shown), the terminal is given the focus first
  /// so there is something to come back to.
  void _openFiles({bool focusTerminal = false}) {
    if (focusTerminal && widget.active && !_composeFocus.hasFocus) _focusTerminal();
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SftpScreen(
        hostId: h.id,
        hostTitle: h.title,
        client: () => _status == _Status.connected ? _client : null,
        onTransferStart: _transferStarted,
        onTransferEnd: _transferEnded,
        onConnectionSuspect: () {
          // Not during a transfer: requests then wait behind the file's
          // data, so a slow answer is no sign of a dead connection.
          if (_status == _Status.connected && _allTransfers == 0) {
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
    final on = _keepScreenOn;
    h.keepScreenOn = on;
    Store.changeHost(h.id, (saved) => saved.keepScreenOn = on).catchError((Object _) {});
    _snack(_keepScreenOn ? 'The screen stays on while connected to this host' : 'The screen may turn off again');
  }

  /// How often a connection is checked. A connection that died without
  /// a word (the phone moved from Wi-Fi to mobile data, a NAT forgot it)
  /// otherwise looks connected, frozen, until TCP gives up minutes later.
  /// When nothing has come from the server since the last check, it is
  /// asked for a reply (which also keeps NATs and firewalls from
  /// forgetting a quiet connection). Only a connection that then stays
  /// silent for [_heartbeatTimeout] more is taken for dead: one that is
  /// only slow (busy sending output over a weak link, say) keeps
  /// delivering something.
  static const _heartbeatEvery = Duration(seconds: 10);
  static const _heartbeatTimeout = Duration(seconds: 15);
  Timer? _heartbeat;

  /// Counts what arrives from the server, on any channel (see
  /// [_WatchedSocket]): something new means the connection is alive.
  int _heard = 0;

  /// [_heard] when the attempt under way began.
  int _heardBefore = 0;
  int _heardAtTick = 0;

  /// Checks in a row that found nothing had come from the server during a
  /// file transfer. The server says so for each piece it gets, so after a
  /// minute of silence the connection is dead, however slow the link.
  int _silentTicks = 0;
  static const _silentTicksInTransfer = 6;

  /// A shell that ends by itself this soon after the login (`exec zellij
  /// attach main` with no session "main", say) doesn't start the automatic
  /// retries over on the next login, so they run out instead of logging
  /// in and out without end. A connection the network drops does: the
  /// network is back once a login works.
  static const _stableAfter = Duration(seconds: 30);
  Timer? _stableTimer;
  bool _quickExit = false;

  void _startHeartbeat(int gen) {
    _heartbeat?.cancel();
    _heardAtTick = _heard;
    _silentTicks = 0;
    _heartbeat = Timer.periodic(_heartbeatEvery, (_) {
      if (gen != _generation || _status != _Status.connected) {
        _stopHeartbeat();
        return;
      }
      final quiet = _heard == _heardAtTick;
      _heardAtTick = _heard;
      _silentTicks = quiet && _visible && _transfers > 0 ? _silentTicks + 1 : 0;
      if (_silentTicks >= _silentTicksInTransfer) {
        _client?.close();
        _retries = 0;
        _onClosed(gen, 'The server stopped answering.');
        return;
      }
      if (!quiet || _pinging) return;
      // No verdict: off screen, the system may hold the app's timers and
      // the network (it is checked on coming back); during this session's
      // file transfer, a reply waits behind the file's data (but see
      // [_silentTicks]). The ping still
      // keeps the connection from being forgotten, and lets TCP find out
      // in time if it is dead.
      if (!_visible || _transfers > 0) {
        _client?.ping().ignore();
        return;
      }
      _checkAlive('The server stopped answering.', timeout: _heartbeatTimeout, heartbeat: true);
    });
    _stableTimer?.cancel();
    _stableTimer = Timer(_stableAfter, () {
      // Up for a while: whatever ended the last ones, the retries start
      // over for the next drop.
      if (gen == _generation && _status == _Status.connected) _retries = 0;
    });
  }

  void _stopHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _stableTimer?.cancel();
    _stableTimer = null;
  }

  /// Checks running: the heartbeat's (slow to judge, see
  /// [_heartbeatTimeout]) and the quick ones (on coming back, from Files).
  int _heartbeatChecks = 0;
  int _quickChecks = 0;
  bool get _pinging => _heartbeatChecks + _quickChecks > 0;

  @visibleForTesting
  bool get debugHeartbeatChecking => _heartbeatChecks > 0;

  /// After a while in the background, or after a network change, the
  /// connection may be dead without either side knowing yet. Ask the server
  /// for a reply, and treat silence as a dropped connection (reported with
  /// [reason]) rather than leaving a frozen screen. Anything else arriving
  /// meanwhile also shows it is alive.
  Future<void> _checkAlive(
    String reason, {
    Duration timeout = const Duration(seconds: 5),
    bool heartbeat = false,
  }) async {
    final gen = _generation;
    final client = _client;
    if (client == null) return;
    final heard = _heard;
    if (heartbeat) {
      _heartbeatChecks++;
    } else {
      _quickChecks++;
    }
    try {
      await client.ping().timeout(timeout);
    } catch (_) {
      // Another check may have handled it already.
      if (gen != _generation || !identical(client, _client)) return;
      if (_heard != heard) return; // slow, not dead
      // Gone to the background meanwhile (the system may have held the
      // reply: checked on coming back), or a transfer started (its data
      // may hold the reply up).
      if (!_visible || (heartbeat && _transfers > 0)) return;
      client.close();
      _retries = 0;
      _onClosed(gen, reason);
    } finally {
      if (heartbeat) {
        _heartbeatChecks--;
      } else {
        _quickChecks--;
      }
    }
  }

  void _transferStarted() {
    _transfers++;
    _allTransfers++;
    _syncWakelock();
  }

  void _transferEnded() {
    if (_transfers > 0) {
      _transfers--;
      _allTransfers--;
    }
    _syncWakelock();
  }

  @visibleForTesting
  void debugTransfer({required bool running}) => running ? _transferStarted() : _transferEnded();

  bool get _canAutoReconnect => h.autoReconnect && _loggedInOnce && !_userClosed;

  @override
  void dispose() {
    _shown?.complete();
    _shown = null;
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    _countdown?.cancel();
    SoftKeyboard.visible.removeListener(_onKeyboardVisible);
    _passwordTimer?.cancel();
    _insetTimer?.cancel();
    if (_wakelockVotes.remove(this)) _applyWakelock();
    _saveDraft();
    final uploading = _attachments.transfer != null;
    _attachments.dispose();
    _compose.dispose();
    _composeFocus.dispose();
    _allTransfers -= _transfers;
    _transfers = 0;
    _attemptCheck?.cancel();
    _uploadCheck?.cancel();
    _generation++;
    _stopLoginTimers();
    _stopHeartbeat();
    _session?.close();
    // Once the half of a file that was on its way is gone from the server.
    if (uploading) {
      final client = _client;
      _attachments.tidied().whenComplete(() => client?.close());
    } else {
      _client?.close();
    }
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- connect

  /// The attempt under way got past the login (it is opening the shell).
  bool _attemptLoggedIn = false;

  /// Tests: holds an attempt between the login and opening the shell.
  @visibleForTesting
  static Future<void> Function()? debugBeforeShell;

  @visibleForTesting
  static DateTime Function() debugNow = DateTime.now;

  Future<SSHSocket> _open() =>
      SSHSocket.connect(_attempt.hostname, _attempt.port, timeout: const Duration(seconds: 15));

  /// Waits until the server greets as SSH servers do. That a connection is
  /// taken says little: a machine that hangs still does so, and some VPNs do
  /// it for a machine that is off.
  Future<void> _greeted() async {
    final socket = await _open();
    socket.done.ignore(); // an error comes on the stream too
    var heard = '';
    final greeted = Completer<bool>();
    void end(bool ok) {
      if (!greeted.isCompleted) greeted.complete(ok);
    }

    final sub = socket.stream.listen(
      (data) {
        heard += latin1.decode(data);
        // At the start of a line: some servers repeat what we said.
        if (RegExp('^SSH-', multiLine: true).hasMatch(heard)) end(true);
        if (heard.length > 10000) end(false);
      },
      onError: (Object e) {
        if (!greeted.isCompleted) greeted.completeError(e);
      },
      onDone: () => end(false),
    );
    try {
      // Our own greeting first: some wait for that.
      socket.sink.add(latin1.encode('SSH-2.0-PocketSSH\r\n'));
      var late = false;
      final ok = await greeted.future.timeout(_loginTimeout, onTimeout: () {
        late = true;
        return false;
      });
      if (ok) return;
      // A busy server says so in place of its greeting ("Exceeded
      // MaxStartups"); a web server says something else.
      final said = heard
          .split(RegExp(r'[\r\n]'))
          .map((l) => l.replaceAll(RegExp(r'[^ -~]'), '').trim())
          .firstWhere((l) => l.isNotEmpty, orElse: () => '');
      if (said.isNotEmpty) {
        throw _NoGreeting('$_server did not greet as an SSH server does, but said: "${said.length > 100 ? '${said.substring(0, 100)}…' : said}". '
            'It may be too busy for the moment, or port ${_attempt.port} is not for SSH.');
      }
      throw _NoGreeting(late
          ? _silent(_loginTimeout)
          : '$_server took the connection, but closed it without a word. It may be starting up or overloaded.');
    } finally {
      unawaited(sub.cancel());
      socket.destroy();
    }
  }

  Future<void> _connect() async {
    final gen = ++_generation;
    _attemptLoggedIn = false;
    _heardBefore = _heard;
    _attempt = h;
    // An attempt still under way (stuck: see [reconnect]) is given up.
    _client?.close();
    _client = null;
    _stopLoginTimers();
    _stopHeartbeat();
    _startSlowTimer(gen);
    // A question still waiting from the attempt before is not asked.
    _dropQuestion();
    _retryTimer?.cancel();
    _stopCountdown();
    _userClosed = false;
    _knownPasswordTried = _questionCancelled = false;
    _passwordsSent = 0;
    _answered.clear();
    _given.clear();
    _loginBegan = _offersKey = false;
    setState(() => _status = _Status.connecting);
    _report();
    _syncWakelock();
    _terminal.cancelSequence(); // of the connection before
    _say('Connecting to ${_attempt.hostname}:${_attempt.port}…');

    SSHClient? client;
    try {
      // There is no use in typing a passphrase for a server that can't be
      // reached. The login gets a connection of its own: this one may be long
      // gone when the passphrase is there.
      if (_asksPassphrase) {
        await _greeted();
        if (gen != _generation) return;
      }
      final identities = await _loadIdentities();
      final socket = _WatchedSocket(await _open(), () {
        if (gen == _generation) _heard++;
      });
      if (gen != _generation) {
        socket.destroy();
        return;
      }
      final known = SSHKnownHosts.parse(await Store.loadKnownHosts());
      if (gen != _generation || !mounted) {
        socket.destroy();
        return;
      }

      if (identities != null && identities.isNotEmpty) {
        _given.add(_Given.key);
        _offersKey = true;
      }
      client = SSHClient(
        socket,
        username: _attempt.username,
        identities: identities,
        // Ask for a host key of a type already on record first, as ssh does.
        algorithms: SSHAlgorithms(
          hostkey: known.hostKeyAlgorithms(_attempt.hostname, port: _attempt.port),
        ),
        onVerifyHostKeyBlob: (type, fingerprint, hostKey) async {
          final ok = await _verifyHostKey(known, fingerprint, hostKey);
          if (ok && gen == _generation) _loginBegan = true;
          return ok;
        },
        // First ask which ways the server takes, as ssh does: no password
        // is asked for, or sent, that it has no use for.
        preferredAuthMethods: const [
          SSHAuthMethod.none,
          SSHAuthMethod.publicKey,
          SSHAuthMethod.password,
          SSHAuthMethod.keyboardInteractive,
        ],
        onPasswordRequest: _passwordRequest,
        onUserInfoRequest: _userInfoRequest,
        onUserauthBanner: (banner) =>
            _write(banner.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n')),
        maxPasswordAttempts: 3,
        maxKeyboardInteractiveAttempts: 3,
        keepAliveInterval: null, // see [_startHeartbeat]
      );
      _client = client;
      _watchLogin(gen, client);

      await client.authenticated;
      _loggedInOnce = true;
      _cuts = 0;
      _note(Store.forgetFailedLogins);
      if (gen == _generation) _attemptLoggedIn = true;
      if (gen == _generation) _watchLogin(gen, client, _sessionTimeout);
      if (debugBeforeShell != null) await debugBeforeShell!();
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
      _stopLoginTimers();
      // Logged in: the automatic retries start over, as the network is
      // back. Not after a shell that ended by itself right after the last
      // login (see [_quickExit]), or they would never run out.
      if (!_quickExit) _retries = 0;
      _quickExit = false;
      _startHeartbeat(gen);
      setState(() => _status = _Status.connected);
      _viewKey.currentState?.forgetTyped(); // a new line, with nothing on it
      _report();
      _attachments.connected();
      // Not over another session or the host list: it waits until this
      // one is shown.
      if (_filesAfterLogin && widget.active) {
        _filesAfterLogin = false;
        // Not taking the focus from a menu or dialog open over the terminal.
        _openFiles(focusTerminal: _onTop);
      } else if (_onTop && !_composeFocus.hasFocus) {
        // The focus, for a hardware keyboard; never the on-screen
        // keyboard, and not while something covers the terminal or the
        // compose bar is being written in.
        _focusTerminal();
      }

      const decoder = Utf8Decoder(allowMalformed: true);
      // A character cut off with the connection comes out as a lone U+FFFD
      // when the stream ends, after the message that it closed: not shown.
      void show(String text) {
        final over = gen != _generation || _status != _Status.connected;
        if (!over || text != '\uFFFD') _terminal.write(text);
      }

      session.stdout.cast<List<int>>().transform(decoder).listen(show);
      session.stderr.cast<List<int>>().transform(decoder).listen(show);

      // The shell ended by itself (the server said how), soon after the
      // login: see [_quickExit].
      void noteExit() {
        if (gen != _generation || _status != _Status.connected) return;
        final ended = session.exitCode != null || session.exitSignal != null;
        if (ended && (_stableTimer?.isActive ?? false)) _quickExit = true;
      }

      session.done.then(
        (_) {
          noteExit();
          _onClosed(gen, 'Connection closed.');
        },
        onError: (Object e) {
          noteExit();
          _onClosed(gen, _describe(e), error: true);
        },
      );
      client.done.then(
        (_) {
          noteExit();
          _onClosed(gen, 'Connection closed.');
        },
        onError: (Object e) {
          noteExit();
          _onClosed(gen, _describe(e), error: true);
        },
      );

      // E.g. `zellij attach --create main`: back into the same session
      // after every reconnect.
      final startup = _attempt.startupCommand.trim();
      if (startup.isNotEmpty) {
        session.write(Uint8List.fromList(utf8.encode('$startup\r')));
      }
    } catch (e) {
      client?.close();
      // An attempt given up for a newer one: what it ran into says nothing
      // about that one.
      if (gen != _generation) return;
      // Retrying can't fix these, so don't reconnect by ourselves after
      // them. A connection cut in the middle of the login (a network
      // handover, a server still booting) is worth retrying, unless the
      // server ended it on purpose (too many failed logins: retrying
      // would only fail again, and look like an attack) or gave up while a
      // question was waiting for you.
      // Only a connection that broke (closed, or a socket error) is the
      // network's doing; not a host key you turned down (dartssh2 reports
      // that as a closed connection too), nor a failed key exchange.
      final abort = e is SSHAuthAbortError && (e.reason == null || e.reason is SSHSocketError);
      if (e is _Cancelled ||
          (e is SSHAuthError && !abort) ||
          (abort && _questionsOpen > 0) ||
          e is SSHHostkeyError ||
          e is SSHKeyDecodeError) {
        _loggedInOnce = false;
        _cuts = 0;
      }
      // Closed already: given up by the app, as the login took too long.
      final cut = abort && _offered && _questionsOpen == 0 && _status == _Status.connecting;
      if (cut) _countCut();
      final turnedAway = cut && _turnedAway;
      if (turnedAway) _loggedInOnce = false;
      if (e is SSHAuthError && !abort && _offered) _noteRefused();
      // Refused: not to be sent again unasked. (Not when it was accepted, and
      // the server then asked for more.)
      if (!_questionCancelled &&
          _given.contains(_Given.password) &&
          (e is SSHAuthFailError || (e is SSHAuthAbortError && e.reason is SSHDisconnectError))) {
        _typedPassword = null;
      }
      _onClosed(
        gen,
        '${_describe(e)}${turnedAway ? ' That happened $_cuts logins in a row, so the server may be turning you away. The app stops trying by itself; coming back after an hour makes one more try.' : ''}',
        error: true,
      );
    }
  }

  void _onClosed(int gen, String message, {bool error = false}) {
    if (gen != _generation || _status == _Status.closed) return;
    _stopLoginTimers();
    _stopHeartbeat();
    // A question on screen is for a connection that is gone: its answer
    // would go nowhere.
    final question = _questionRoute;
    _questionRoute = null;
    if (question != null && question.isActive) {
      // What was being typed into it (a password, say) must not go on
      // into the compose bar or the terminal, where the focus would go
      // back to: nothing takes it, and the keyboard closes.
      _focus.canRequestFocus = false;
      _composeFocus.canRequestFocus = false;
      question.navigator?.removeRoute(question);
      _softKeyboard = false;
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide').catchError((Object _) {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _composeFocus.canRequestFocus = true;
        _focus.canRequestFocus = true;
      });
    }
    // A question still waiting is for a connection that is gone.
    _dropQuestion();
    _session = null;
    _client?.close();
    _client = null;
    if (!mounted) return;
    _restoreUnsent('The connection dropped right after you sent your message. '
        'It is back in the compose bar, in case it did not arrive.');
    setState(() {
      _status = _Status.closed;
      _ctrl = false;
      _alt = false;
    });
    _terminal.cancelSequence(); // cut off with the connection
    _write('\r\n');
    _say(message, color: error ? 31 : 90);
    if (_canAutoReconnect && _visible && _retries < _retryDelays.length) {
      final delay = _retryDelays[_retries++];
      _say('Reconnecting in $delay s… (press Enter or tap ⟳ to retry now)');
      _retryTimer = Timer(Duration(seconds: delay), () {
        _stopCountdown();
        if (mounted && _status == _Status.closed && _canAutoReconnect) _connect();
      });
      _retryAt = DateTime.now().add(Duration(seconds: delay));
      _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      // Files asked for: not to pop up over the terminal after some much
      // later login.
      _filesAfterLogin = false;
      _say('Press Enter or tap ⟳ to reconnect.');
    }
    _report();
    _syncWakelock();
  }

  /// [text] in lines as wide as the terminal, broken between words.
  String _wrapped(String text) {
    // Some letters are two cells wide.
    int cells(String s) => s.runes.fold(0, (n, r) => n + unicodeV11.wcwidth(r));
    final lines = <String>[''];
    for (final word in text.split(' ')) {
      if (lines.last.isEmpty) {
        lines.last = word;
      } else if (cells('${lines.last} $word') <= _terminal.viewWidth) {
        lines.last += ' $word';
      } else {
        lines.add(word);
      }
    }
    return lines.join('\r\n');
  }

  void _stopCountdown() {
    _countdown?.cancel();
    _countdown = null;
    _retryAt = null;
    _report();
  }

  void _disconnect({bool restore = true}) {
    // Disconnecting a connection that seems stuck: what was sent may not
    // have arrived. (Not when leaving the terminal: no compose bar to put
    // it in.)
    if (restore) {
      _restoreUnsent('Your last message is back in the compose bar: the server had not confirmed it.');
    }
    _unconfirmed.clear();
    _stopLoginTimers();
    _stopHeartbeat();
    _dropQuestion();
    _filesAfterLogin = false;
    _userClosed = true;
    _retryTimer?.cancel();
    _stopCountdown();
    _generation++;
    _session?.close();
    _client?.close();
    _session = null;
    _client = null;
    _terminal.cancelSequence(); // cut off with the connection
    if (mounted) setState(() => _status = _Status.closed);
    _report();
    _syncWakelock();
  }

  static String _broke(Object e) => 'The connection was lost${e is SocketException ? ' (${e.osError?.message ?? e.message})' : ''}.';

  /// What the server is called in messages.
  String get _server => _attempt.label.trim().isEmpty ? _attempt.hostname : _attempt.label.trim();

  String _silent(Duration time) => '$_server took the connection, but said nothing in ${time.inSeconds} s. '
      '${_loggedInOnce ? 'It may be overloaded, or the network was cut off.' : 'It may be starting up or overloaded, a VPN may have taken the connection in its place, or port ${_attempt.port} is not for SSH.'}';

  /// What to say of a login that the server refused. Only what it was given
  /// in the last step is sure to be refused: the steps before may have been
  /// accepted.
  String get _refused {
    if (_given.isEmpty) {
      return '$_server does not take a password, and this host has no key. Edit the host to add the key that the server knows.';
    }
    final what = _given.contains(_Given.password)
        ? 'the password${_given.contains(_Given.answer) ? ' or the code' : ''}'
        : _given.contains(_Given.answer)
            ? 'the answer'
            : 'the key';
    return '$_server answered, but did not accept $what.${what == 'the key' ? ' It takes no password.' : ''} $_refusedHint';
  }

  /// What may be behind it.
  String get _refusedHint {
    final check = [
      'the user name',
      if (_attempt.auth == AuthMethod.key && (_attempt.privateKey ?? '').trim().isNotEmpty) 'the key',
      if (_given.contains(_Given.password)) 'the password',
    ];
    return 'If this worked before, the server itself may have a problem, such as accounts or home folders that it can\'t get to. '
        'Otherwise check ${_list(check)}.';
  }

  static String _list(List<String> of) =>
      of.length == 1 ? of.single : '${of.take(of.length - 1).join(', ')} and ${of.last}';

  String _describe(Object e) {
    if (e is _Cancelled) return 'Cancelled.';
    if (e is _NoGreeting) return e.message;
    if (e is SSHAuthFailError) return _questionCancelled ? 'Cancelled.' : _refused;
    if (e is SSHAuthAbortError && e.reason is SSHHostkeyError) {
      return 'Host key not accepted. Connection closed.';
    }
    if (e is SSHAuthAbortError) {
      final reason = e.reason;
      // The server's own words, when it said why.
      if (reason is SSHDisconnectError && reason.message.trim().isNotEmpty) {
        final message = reason.message.trim();
        return 'Login did not complete: the server closed the connection ($message).'
            '${message.toLowerCase().contains('too many') && _given.isNotEmpty ? ' $_refusedHint' : ''}';
      }
      // The secure connection could not be set up (no key exchange or
      // cipher in common, say): what went wrong.
      final why = switch (reason) {
        SSHHandshakeError(:final message) || SSHPacketError(:final message) => message,
        SSHInternalError(:final error) => '$error'.replaceFirst('Bad state: ', ''),
        _ => '',
      };
      if (why.trim().isNotEmpty) return 'Could not set up a secure connection: ${why.trim()}.';
      return 'Login did not complete: ${e.message.replaceFirst(RegExp(r'[\s.]+$'), '')}.';
    }
    if (e is SSHHostkeyError) return 'Host key not accepted. Connection closed.';
    if (e is SSHKeyDecodeError) {
      return 'The private key could not be read. Is the passphrase right?';
    }
    if (e is SSHSocketError) return _broke(e.error);
    // (An OSError: the connection was gone again before it could be used.)
    if (e is OSError) return unreachable(SocketException(e.message, osError: e), _server, _attempt.hostname, _attempt.port);
    if (e is SocketException) {
      if (_status == _Status.connected) return _broke(e);
      return unreachable(e, _server, _attempt.hostname, _attempt.port);
    }
    if (e is TimeoutException) return 'Timed out connecting to $_server.';
    if (e is SSHError) return 'SSH error: $e';
    return 'Error: $e';
  }

  // ---------------------------------------------------------- authentication

  /// Whether [_loadIdentities] has to ask for the key's passphrase.
  bool get _asksPassphrase {
    final pem = _attempt.privateKey?.trim() ?? '';
    return _attempt.auth == AuthMethod.key &&
        pem.isNotEmpty &&
        (_attempt.passphrase ?? '').isEmpty &&
        _typedPassphrase == null &&
        SSHKeyPair.isEncryptedPem(pem);
  }

  Future<List<SSHKeyPair>?> _loadIdentities() async {
    final pem = _attempt.privateKey?.trim() ?? '';
    if (_attempt.auth != AuthMethod.key || pem.isEmpty) return null;
    String? passphrase = _attempt.passphrase;
    if ((passphrase == null || passphrase.isEmpty) && SSHKeyPair.isEncryptedPem(pem)) {
      // Typed before, while this session is open (only in memory, like a
      // typed password): reconnecting doesn't ask again.
      passphrase = _typedPassphrase ??
          await _askText(
            title: 'Key passphrase',
            message: 'The private key for ${_attempt.title} is protected by a passphrase.',
          );
      if (passphrase == null) throw const _Cancelled();
      try {
        final keys = SSHKeyPair.fromPem(pem, passphrase);
        if (pem == h.privateKey?.trim()) _typedPassphrase = passphrase;
        return keys;
      } catch (_) {
        _typedPassphrase = null;
        rethrow;
      }
    }
    return SSHKeyPair.fromPem(pem, passphrase);
  }

  /// The one typed is the newer one: the saved one was refused, or there is
  /// none.
  String? get _knownPassword => _typedPassword ?? _attempt.password;

  /// The password known at the start, the first time it is asked for.
  String? _takeKnownPassword() {
    if (_knownPasswordTried) return null;
    _knownPasswordTried = true;
    return _knownPassword;
  }

  Future<String?> _passwordRequest() async {
    if (_questionCancelled) return null;
    final afterKey = _given.contains(_Given.key);
    _given
      ..clear()
      ..add(_Given.password);
    // Asked again: the server refused the one before.
    final again = _passwordsSent > 0;
    if (again) _typedPassword = null;
    final known = _takeKnownPassword();
    if (known != null) {
      _passwordsSent++;
      return known;
    }
    if (afterKey || again) _noteRefused();
    final gen = _generation;
    final p = await _askText(
      title: 'Password',
      message: '${_attempt.address}\n${again ? 'The server did not accept the password. Try again.' : 'The server has answered, and asks for your password.${afterKey ? ' The key alone does not log you in here.' : ''}'}',
    );
    // Of an attempt given up meanwhile: no matter for the one after it.
    if (gen != _generation) return null;
    _questionCancelled = p == null;
    if (p == null) return null;
    _passwordsSent++;
    if (_sameLogin(_attempt, h)) _typedPassword = p;
    return p;
  }

  /// Whether [a] and [b] log in to the same server as the same user: a
  /// password typed for one is for the other. (Not after the host was
  /// edited to another server while the question waited.)
  static bool _sameLogin(Host a, Host b) => a.hostname == b.hostname && a.port == b.port && a.username == b.username;

  /// Keyboard-interactive login (used by many servers for passwords and
  /// for one-time codes).
  Future<List<String>?> _userInfoRequest(SSHUserInfoRequest request) async {
    if (_questionCancelled) return null; // not asked in another way
    final gen = _generation;
    final answers = <String>[];
    for (final prompt in request.prompts) {
      final isPassword = !prompt.echo && asksPassword(prompt.promptText);
      // The same question again: the server refused the answer. If it is the
      // first one, it starts over, and any of the answers may be the wrong
      // one; if not (a new password that is too short), those before are right.
      String? refused;
      if (_answered.contains(prompt.promptText)) {
        if (_answered.first != prompt.promptText) {
          _given
            ..clear()
            ..add(isPassword ? _Given.password : _Given.answer);
        }
        final password = _given.contains(_Given.password);
        if (password) _typedPassword = null;
        refused = password && _given.contains(_Given.answer)
            ? 'The server did not accept the password or the code. Try again from the start.'
            : 'The server did not accept the ${password ? 'password' : 'answer'}. Try again.';
        _answered.clear();
      }
      if (_answered.isEmpty) _given.clear(); // the steps before are done
      _answered.add(prompt.promptText);
      _given.add(isPassword ? _Given.password : _Given.answer);
      final known = isPassword ? _takeKnownPassword() : null;
      if (known != null) {
        answers.add(known);
        continue;
      }
      final message = [
        request.instruction.trim(),
        ?refused,
        prompt.promptText.trim(),
      ].where((s) => s.isNotEmpty).join('\n');
      if (refused != null || _offersKey) _noteRefused();
      final answer = await _askText(
        title: request.name.trim().isEmpty ? _attempt.address : request.name.trim(),
        message: message,
        obscure: !prompt.echo,
      );
      if (gen != _generation) return null;
      _questionCancelled = answer == null;
      if (answer == null) return null;
      if (isPassword && _sameLogin(_attempt, h)) _typedPassword = answer;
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
    final status = known.verify(_attempt.hostname, hostKey, port: _attempt.port);
    switch (status) {
      case SSHKnownHostStatus.known:
        return true;
      case SSHKnownHostStatus.revoked:
        _say('The host key of ${_attempt.hostname} has been revoked.', color: 31);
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
        text = SSHKnownHosts.removeHost(text, _attempt.hostname, port: _attempt.port);
      }
      final line = SSHKnownHosts.line(_attempt.hostname, hostKey, port: _attempt.port);
      if (text.isNotEmpty && !text.endsWith('\n')) text += '\n';
      await Store.saveKnownHosts('$text$line\n');
    } catch (e) {
      _say('Could not save the host key: $e', color: 33);
    }
  }

  // ------------------------------------------------------------------ input

  void _onInput(String data) {
    if (_passwordTimer != null) {
      // Not while typing: the keyboard is attached again for it.
      _passwordTimer!.cancel();
      _passwordTimer = null;
      _lookForPassword();
    }
    // The keyboard completes and replaces words from what it typed: any
    // other input to the program ends that word: a click can go to another
    // pane of zellij, but the wheel only scrolls. So does a typed letter
    // that becomes a key with Ctrl or Alt, or a line break.
    final word = _viewKey.currentState?.typingWord ?? false; // Ctrl and Alt wait for a key
    if (!isWheelReport(data) && !isAutomaticReply(data)) {
      _viewKey.currentState?.forgetTyped(
        evenTyping: (_ctrl || _alt) && !word || data.contains(RegExp(r'[\r\n]')),
      );
    }
    if (_status != _Status.connected) {
      // Disconnected, or connecting for a while: Enter starts again.
      if (data.contains('\r')) reconnect();
      return;
    }
    final session = _session;
    if (session == null) return;
    // Mouse clicks, wheel events and pastes go as they are: sticky Ctrl and
    // Alt wait for a key.
    if (!isTerminalReport(data) && !word) {
      if (_ctrl) data = _applyCtrl(data);
      if (_alt) data = '\x1b$data';
      if (_ctrl || _alt) {
        setState(() {
          _ctrl = false;
          _alt = false;
        });
      }
    }
    // What the user typed or pasted brings a panned view back to the cursor;
    // mouse reports and the terminal's own replies don't.
    if (!isMouseReport(data) && !isAutomaticReply(data)) _touchKey.currentState?.revealCursor();
    // The oldest mouse encoding sends its numbers as single bytes.
    final raw = data.startsWith('\x1b[M') && _terminal.mouseReportMode == MouseReportMode.normal;
    session.write(Uint8List.fromList(raw ? latin1.encode(data) : utf8.encode(data)));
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

  /// Messages sent from the compose bar that the server hasn't shown it
  /// got yet, oldest first, numbered in the order they were sent, and
  /// whether Enter went with them. If the connection drops first, they
  /// may have gone nowhere, and are put back in the compose bar.
  final _unconfirmed = <({int id, String text, bool enter})>[];
  int _sentCount = 0;

  /// Puts [_unconfirmed] back in the compose bar, ahead of a draft started
  /// meanwhile, saying so with [message].
  void _restoreUnsent(String message) {
    if (_unconfirmed.isEmpty) return;
    final unsent = _unconfirmed.map((m) => m.text).join('\n\n');
    final insertedOnly = _unconfirmed.any((m) => !m.enter);
    _unconfirmed.clear();
    if (!mounted) return;
    // Text inserted without Enter that did arrive is still on the
    // program's input line (zellij keeps it): sending it again would
    // double it.
    _notice = insertedOnly ? '$message Text inserted without Enter may also still be on the program\'s input line.' : message;
    final draft = _compose.text;
    _compose.text = draft.trim().isEmpty ? unsent : '$unsent\n\n$draft';
    setState(() => _composeOpen = true);
    _showNotice();
  }

  /// A message is on its way (its Enter follows the text shortly).
  bool _sending = false;

  Future<void> _sendCompose({bool enter = true}) async {
    // Not two at once: the second's text would go out before the first's
    // Enter, joining them on one line. It stays in the compose bar.
    if (_sending) return;
    _sending = true;
    try {
      await _send(enter: enter);
    } finally {
      _sending = false;
    }
  }

  Future<void> _send({required bool enter}) async {
    final text = _compose.text.replaceAll('\r\n', '\n');
    if (_session == null) {
      // The text stays, to send once connected.
      if (_status == _Status.closed) {
        reconnect();
        _snack('Not connected: reconnecting. Send again once connected.');
      } else {
        _snack('Not connected yet');
      }
      return;
    }
    if (!_attachments.isEmpty && _attachments.error == null) {
      _snack('A file is still on its way to the server. Send once its path is in the message.', seconds: 4);
      return;
    }
    if (text.isNotEmpty) {
      // As a paste, so a multi-line message arrives as one message in
      // programs that support bracketed paste (Claude Code, shells, editors).
      _terminal.paste(text);
      _unconfirmed.add((id: ++_sentCount, text: text, enter: enter));
      _compose.clear();
      if (enter) await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    if (enter) _terminal.textInput('\r');
    final client = _client;
    if (client == null || _unconfirmed.isEmpty) return;
    // The server answers a ping after all that was sent before it: then
    // the messages sent so far have arrived (and only those: one sent
    // while the ping is on its way waits for its own). The ping goes once
    // what was just written has gone out (it takes a few steps to get to
    // the connection).
    await Future<void>.delayed(Duration.zero);
    if (!identical(client, _client)) return;
    final upTo = _sentCount;
    client.ping().then((_) {
      if (!identical(client, _client)) return;
      _unconfirmed.removeWhere((m) => m.id <= upTo);
      if (mounted) _draftChanged();
    }, onError: (Object _) {});
  }

  // ------------------------------------------------------------ attachments

  Future<void> _attach({required bool picture}) async {
    PickedCopies.hold();
    try {
      final files = await FilePicker.pickFiles(
        type: picture ? FileType.image : FileType.any,
        // An iPhone's photos as JPEG: agents can't read HEIC.
        darwinOptions: const DarwinOptions(assetRepresentationMode: DarwinAssetRepresentationMode.compatible),
      );
      if (mounted) _attachments.add(files);
    } catch (e) {
      _snack('Could not open the file picker: $e');
    } finally {
      PickedCopies.release();
    }
  }

  /// Puts the path of an uploaded file in the message, where the cursor is;
  /// ahead of a word being typed, not in the middle of it.
  void _insertPath(String path) {
    if (!mounted) return;
    final v = _compose.value;
    final typing = v.composing.isValid && !v.composing.isCollapsed;
    final at = typing ? v.composing.start : (v.selection.isValid ? v.selection.end : v.text.length);
    final before = v.text.substring(0, at);
    final after = v.text.substring(at);
    final piece = '${before.isEmpty || before.endsWith(' ') || before.endsWith('\n') ? '' : ' '}$path'
        '${after.startsWith(' ') || after.startsWith('\n') ? '' : ' '}';
    final selection = !v.selection.isValid
        ? TextSelection.collapsed(offset: before.length + piece.length)
        : !v.selection.isCollapsed && v.selection.end == at
        ? v.selection // selected text stays as it is: the path is behind it
        : TextSelection(
            baseOffset: v.selection.baseOffset + (v.selection.baseOffset >= at ? piece.length : 0),
            extentOffset: v.selection.extentOffset + (v.selection.extentOffset >= at ? piece.length : 0),
          );
    _compose.value = TextEditingValue(
      text: '$before$piece$after',
      selection: selection,
      composing: typing
          ? TextRange(start: v.composing.start + piece.length, end: v.composing.end + piece.length)
          : TextRange.empty,
    );
    setState(() => _composeOpen = true);
  }

  /// How the picked files are doing, above the compose bar.
  Widget _uploadBar() => ListenableBuilder(
        listenable: _attachments,
        builder: (context, _) {
          final a = _attachments;
          if (a.isEmpty) return const SizedBox.shrink();
          final error = a.error;
          final t = a.transfer;
          final more = a.length > 1 ? ' (${a.length - 1} more to go)' : '';
          final text = error != null
              ? 'Could not send ${a.name}: $error'
              : t == null
                  ? '${a.name} waits for the connection$more'
                  : 'Sending ${a.name}$more';
          return Material(
            color: TerminalColors.panel,
            child: Row(
              children: [
                const SizedBox(width: 12),
                if (error != null)
                  const Icon(Icons.error_outline, size: 20, color: TerminalColors.disconnected)
                else
                  _UploadProgress(transfer: t),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 13)),
                ),
                if (error != null)
                  IconButton(
                    tooltip: 'Try again',
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    onPressed: a.retry,
                  ),
                IconButton(
                  tooltip: 'Don\'t send the file',
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: a.cancel,
                ),
              ],
            ),
          );
        },
      );

  // ------------------------------------------------------------------ links

  Future<void> _showLinks() async {
    final links = linksIn(_terminal.buffer);
    for (final l in _hiddenLinks.newestFirst) {
      if (!links.contains(l)) links.add(l);
    }
    if (links.isEmpty) {
      _snack('No web links in the terminal');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final link in links)
              ListTile(
                title: Text(link, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                trailing: IconButton(
                  tooltip: 'Copy link',
                  icon: const Icon(Icons.content_copy),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Clipboard.setData(ClipboardData(text: link));
                    _snack('Link copied');
                  },
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openLink(link);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openLink(String link) async {
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) _snack('Could not open the link');
  }

  Widget _composeBar() {
    return Material(
      color: TerminalColors.panel,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 6, 0, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            PopupMenuButton<bool>(
              tooltip: 'Attach a picture or file',
              icon: const Icon(Icons.attach_file, color: Colors.white70),
              onSelected: (picture) => _attach(picture: picture),
              itemBuilder: (_) => const [
                PopupMenuItem(value: true, child: Text('Photo or screenshot')),
                PopupMenuItem(value: false, child: Text('File')),
              ],
            ),
            Expanded(
              child: TextField(
                controller: _compose,
                focusNode: _composeFocus,
                minLines: 1,
                maxLines: 6,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(color: Colors.white, fontSize: 15),
                cursorColor: TerminalColors.accent,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Write a message…',
                  hintStyle: const TextStyle(color: Colors.white54),
                  filled: true,
                  fillColor: TerminalColors.field,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: TerminalColors.accent),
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
                child: const SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(Icons.send, color: TerminalColors.accent),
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

  /// What is selected: for the bar beside it and the menu alike.
  Future<void> _copy() async {
    final text = _touchKey.currentState?.selected;
    if (text == null) {
      _snack('Long-press the text to select it first. Drag on for more.', seconds: 4);
      return;
    }
    if (await _toClipboard(text)) _touchKey.currentState?.clearSelected();
  }

  /// Something was selected in a program on the server (zellij, tmux, vim),
  /// which leaves the copying to the terminal. Only for the session the user
  /// is looking at, and always said: the next paste may be of this text.
  void _programCopies(List<String> args) {
    if (!_onTop || !_visible) return;
    final text = copiedByProgram(args);
    if (text == null) return;
    _toClipboard(text);
    // The same double tap also selected the word here.
    if (_touchKey.currentState?.selected?.trim() == text.trim()) _touchKey.currentState?.clearSelected();
  }

  Future<bool> _toClipboard(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      _snack('Copied: ${beginningOf(text)}');
      return true;
    } catch (_) {
      // Android takes about a megabyte.
      _snack('The phone could not copy this. Is it very long?', seconds: 4);
      return false;
    }
  }

  // --------------------------------------------------------------- dialogs

  void _write(String text) => _terminal.write(text);

  /// Writes [text], the app's own, on lines of its own; grey unless [color].
  void _say(String text, {int color = 90}) => _write('\x1b[${color}m${_wrapped(text)}\x1b[0m\r\n');

  /// The compose bar and the keys row, so messages don't cover them.
  final _bottomBars = GlobalKey();

  void _snack(String text, {int seconds = 2}) {
    // A session in the background says nothing over the one on screen.
    if (!mounted || !widget.active) return;
    final covered = _bottomBars.currentContext?.size?.height ?? extraKeysHeight;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        duration: Duration(seconds: seconds),
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(12, 0, 12, covered + 8),
      ));
  }

  Future<String?> _askText({
    required String title,
    String? message,
    bool obscure = true,
  }) async {
    _questionOpened();
    try {
      return await _askTextNow(title: title, message: message, obscure: obscure);
    } finally {
      _questionClosed();
    }
  }

  Future<String?> _askTextNow({
    required String title,
    String? message,
    required bool obscure,
  }) async {
    if (!await _untilShown()) return null;
    final controller = TextEditingController();
    return _showQuestion<String>((ctx) => AlertDialog(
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
    _questionOpened();
    try {
      return await _hostKeyDialogNow(changed: changed, type: type, fingerprint: fingerprint);
    } finally {
      _questionClosed();
    }
  }

  void _questionOpened() {
    _questionsOpen++;
    if (mounted) setState(() {}); // the ⟳ button
  }

  void _questionClosed() {
    if (--_questionsOpen > 0 || !mounted) return;
    // The time spent answering is not the server's: its timeout, and the
    // wait before ⟳ gives the attempt up, start afresh.
    _rewatchLogin?.call();
    if (_status == _Status.connecting) _startSlowTimer(_generation);
    setState(() {});
  }

  Future<_KeyChoice> _hostKeyDialogNow({
    required bool changed,
    required String type,
    required String fingerprint,
  }) async {
    if (!await _untilShown()) return _KeyChoice.cancel;
    final result = await _showQuestion<_KeyChoice>((ctx) => AlertDialog(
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
                  ? 'The key ${_attempt.hostname} sent does not match the one you '
                      'trusted before. Someone may be intercepting the '
                      'connection, or the server was reinstalled. Continue only '
                      'if you know why it changed.'
                  : 'This is the first connection to ${_attempt.hostname}. To be '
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

  Completer<void>? _shown;

  /// A session in the background that needs an answer (a password or a
  /// passphrase on reconnecting, say) is marked as waiting for you, and
  /// asks once you open it: never over what you are doing, where your
  /// typing would go into its question.
  ///
  /// False if the question is not to be asked any more: the screen is gone,
  /// or the connection attempt it was for is over.
  Future<bool> _untilShown() async {
    final gen = _generation;
    final session = widget.session;
    if (!mounted) return false;
    if (session == null || widget.active) return true;
    if (!session.attention) _questionMarked = true;
    session.report(attention: true);
    await (_shown ??= Completer<void>()).future;
    return mounted && gen == _generation && _status == _Status.connecting;
  }

  /// Closes this session for good: the connection, and its screen.
  Future<void> _closeSession() async {
    final session = widget.session;
    if (session == null) return;
    if (_status != _Status.closed && !await _confirmClose()) return;
    session.close();
  }

  Future<bool> _confirmClose() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Close this session?'),
        content: Text('The connection to ${_attempt.hostname} will be closed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Close')),
        ],
      ),
    );
    return ok == true;
  }

  /// The other open sessions, to switch to; and the host list, to open
  /// another.
  Future<void> _showSessions() async {
    final session = widget.session;
    if (session == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListenableBuilder(
          listenable: session.owner,
          builder: (ctx, _) => ListView(
            shrinkWrap: true,
            children: [
              for (final s in session.owner.all)
                SessionTile(
                  session: s,
                  selected: identical(s, session),
                  onTap: () {
                    if (!identical(s, session)) _leave();
                    s.show();
                    Navigator.pop(ctx);
                    // A session that is disconnected connects again.
                    (s.key.currentState as TerminalScreenState?)?.reconnect();
                  },
                ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('Hosts, or another connection'),
                onTap: () {
                  _leave();
                  session.owner.showList();
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> _confirmDisconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disconnect?'),
        content: Text('The session on ${_attempt.hostname} will be closed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Disconnect')),
        ],
      ),
    );
    return ok == true;
  }

  // ------------------------------------------------------------------- build

  Future<void> _chooseWidth() async {
    final choice = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Terminal width'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'Wider than the screen, the terminal pans sideways with a swipe. '
              'Pinch to change the text size instead.',
            ),
          ),
          for (final w in terminalWidths)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              title: Text(w == 0 ? 'Fit the screen' : 'At least $w columns'),
              trailing: w == _columns ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, w),
            ),
        ],
      ),
    );
    if (choice != null && choice != _columns) _setColumns(choice);
  }

  // ------------------------------------------------------------------- build

  ({String text, Color color}) get _statusLine {
    final retryAt = _retryAt;
    if (_status == _Status.closed && retryAt != null) {
      final left = retryAt.difference(DateTime.now()).inSeconds + 1;
      return (text: 'reconnecting in ${left.clamp(1, 99)} s', color: TerminalColors.connecting);
    }
    return switch (_status) {
      _Status.connecting => (text: 'connecting…', color: TerminalColors.connecting),
      _Status.connected => (
          text: _columns > 0 ? '${_attempt.address} · ${_terminal.viewWidth} columns' : _attempt.address,
          color: TerminalColors.connected,
        ),
      _Status.closed => (text: 'disconnected', color: TerminalColors.disconnected),
    };
  }

  /// An app-bar button that is on or off, and looks it.
  Widget _toggle({
    required String tooltip,
    required bool on,
    required IconData icon,
    required IconData onIcon,
    required VoidCallback onPressed,
  }) =>
      IconButton(
        tooltip: tooltip,
        isSelected: on,
        icon: Icon(icon),
        selectedIcon: Icon(onIcon),
        style: IconButton.styleFrom(
          foregroundColor: on ? TerminalColors.onAccent : Colors.white,
          backgroundColor: on ? TerminalColors.accent : null,
        ),
        onPressed: onPressed,
      );

  @override
  Widget build(BuildContext context) {
    final status = _statusLine;

    final session = widget.session;
    final screen = Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: TerminalColors.bar,
          foregroundColor: Colors.white,
          titleSpacing: 0,
          leading: session == null
              ? null
              : IconButton(
                  tooltip: 'Hosts and sessions',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: session.owner.showList,
                ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_title, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
              Row(
                children: [
                  Icon(Icons.circle, size: 8, color: status.color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      status.text,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            if (session != null)
              ListenableBuilder(
                listenable: session.owner,
                builder: (context, _) {
                  final all = session.owner.all;
                  if (all.length < 2) return const SizedBox.shrink();
                  final waiting = all.any((s) => s.attention);
                  return IconButton(
                    tooltip: waiting ? 'Sessions (one is waiting for you)' : 'Sessions',
                    onPressed: _showSessions,
                    icon: Badge(
                      label: Text('${all.length}'),
                      backgroundColor: waiting ? TerminalColors.accent : Colors.white24,
                      textColor: waiting ? TerminalColors.onAccent : Colors.white,
                      child: const Icon(Icons.layers_outlined),
                    ),
                  );
                },
              ),
            if (_status == _Status.closed || (_status == _Status.connecting && _slowAttempt && _questionsOpen == 0))
              IconButton(
                tooltip: 'Reconnect',
                icon: const Icon(Icons.refresh),
                onPressed: reconnect,
              ),
            _toggle(
              tooltip: _composeOpen ? 'Close compose bar' : 'Compose bar',
              on: _composeOpen,
              icon: Icons.edit_note,
              onIcon: Icons.edit_note,
              onPressed: _toggleCompose,
            ),
            _toggle(
              tooltip: _keyboardOpen ? 'Hide keyboard' : 'Show keyboard',
              on: _keyboardOpen,
              icon: Icons.keyboard_outlined,
              onIcon: Icons.keyboard_hide,
              onPressed: _toggleKeyboard,
            ),
            PopupMenuButton<String>(
              tooltip: 'More',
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
                  case 'width':
                    await _chooseWidth();
                  case 'suggestions':
                    _toggleSuggestions();
                  case 'screen':
                    _toggleKeepScreenOn();
                  case 'files':
                    _openFiles();
                  case 'links':
                    await _showLinks();
                  case 'disconnect':
                    _disconnect();
                    _write('\r\n');
                    _say('Disconnected.');
                  case 'close':
                    await _closeSession();
                }
              },
              itemBuilder: (_) => [
                if (_status == _Status.connected)
                  const PopupMenuItem(value: 'files', child: Text('Files (SFTP)')),
                const PopupMenuItem(value: 'paste', child: Text('Paste')),
                const PopupMenuItem(value: 'copy', child: Text('Copy')),
                const PopupMenuItem(value: 'links', child: Text('Links…')),
                const PopupMenuItem(value: 'bigger', child: Text('Larger text')),
                const PopupMenuItem(value: 'smaller', child: Text('Smaller text')),
                PopupMenuItem(
                  value: 'width',
                  child: Text(_columns == 0 ? 'Terminal width…' : 'Terminal width ($_columns)…'),
                ),
                CheckedPopupMenuItem(
                  value: 'suggestions',
                  checked: _suggestions,
                  child: const Text('Word suggestions'),
                ),
                CheckedPopupMenuItem(
                  value: 'screen',
                  checked: _keepScreenOn,
                  child: const Text('Keep screen on'),
                ),
                if (_status != _Status.closed)
                  const PopupMenuItem(value: 'disconnect', child: Text('Disconnect')),
                if (session != null) const PopupMenuItem(value: 'close', child: Text('Close session')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: TouchTerminal(
                  key: _touchKey,
                  terminal: _terminal,
                  controller: _controller,
                  viewKey: _viewKey,
                  focusNode: _focus,
                  fontSize: _fontSize,
                  onFontSize: _setFontSize,
                  columns: _columns,
                  softKeyboard: _softKeyboard,
                  suggestions: _suggestions && !_atPassword,
                  onPlainTap: _onPlainTap,
                  onUnscrollableSwipe: _onUnscrollableSwipe,
                  onCopy: (_) => _copy(),
                ),
              ),
              Column(
                key: _bottomBars,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _uploadBar(),
                  if (_composeOpen) _composeBar(),
                  ExtraKeysBar(
                    ctrl: _ctrl,
                    alt: _alt,
                    onToggleCtrl: () => _toggleModifier(() => _ctrl = !_ctrl),
                    onToggleAlt: () => _toggleModifier(() => _alt = !_alt),
                    onKey: _sendKey,
                    onText: _terminal.textInput,
                  ),
                ],
              ),
            ],
          ),
        ),
    );
    // Among several sessions, Back belongs to the home screen (to the
    // list); a screen of its own asks before disconnecting.
    if (session != null) return screen;
    return PopScope(
      canPop: _status == _Status.closed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDisconnect() && mounted) {
          _disconnect(restore: false);
          Navigator.of(context).pop();
        }
      },
      child: screen,
    );
  }
}

/// The ring that fills as a file goes out; a clock while it has to wait.
class _UploadProgress extends StatefulWidget {
  const _UploadProgress({required this.transfer});

  final Transfer? transfer;

  @override
  State<_UploadProgress> createState() => _UploadProgressState();
}

class _UploadProgressState extends State<_UploadProgress> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.transfer;
    return SizedBox(
      width: 20,
      height: 20,
      child: t == null
          ? const Icon(Icons.schedule, size: 20, color: Colors.white70)
          : CircularProgressIndicator(strokeWidth: 3, value: t.fraction, color: TerminalColors.accent),
    );
  }
}

/// A row for an open session: its name, how its connection is, and a mark
/// when its program rang the bell while you were elsewhere.
class SessionTile extends StatelessWidget {
  const SessionTile({super.key, required this.session, this.selected = false, this.onTap, this.trailing});

  final OpenSession session;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? trailing;

  static ({String text, Color color}) describe(SessionStatus status) => switch (status) {
        SessionStatus.connecting => (text: 'connecting…', color: TerminalColors.connecting),
        SessionStatus.connected => (text: 'connected', color: TerminalColors.connected),
        SessionStatus.reconnecting => (text: 'reconnecting', color: TerminalColors.connecting),
        SessionStatus.closed => (text: 'disconnected', color: TerminalColors.disconnected),
      };

  @override
  Widget build(BuildContext context) {
    final status = describe(session.status);
    return ListTile(
      selected: selected,
      leading: Badge(
        isLabelVisible: session.attention,
        backgroundColor: TerminalColors.accent,
        child: Icon(Icons.terminal, color: status.color),
      ),
      title: Text(session.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${session.host.address} · ${session.attention ? 'waiting for you' : status.text}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}
