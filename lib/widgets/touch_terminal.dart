import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

import '../services/copied_text.dart';
import '../services/soft_keyboard.dart';
import '../theme.dart';

/// Space around the terminal's text, inside its black background.
const terminalPadding = EdgeInsets.all(4);

/// Font sizes the terminal can have (pinch, menu).
const minFontSize = 6.0;
const maxFontSize = 32.0;

/// Terminal widths offered in the menu, in columns; 0 fits the screen.
const terminalWidths = [0, 80, 100, 120, 160];

/// The size of one character cell, measured the way xterm's painter measures
/// it, so a width in columns can be turned into pixels before layout.
Size terminalCellSize(double fontSize, TextScaler scaler) {
  const sample = 'mmmmmmmmmm';
  final style = TerminalStyle(fontSize: fontSize).toTextStyle();
  final builder = ui.ParagraphBuilder(style.getParagraphStyle())
    ..pushStyle(style.getTextStyle(textScaler: scaler))
    ..addText(sample);
  final paragraph = builder.build()..layout(const ui.ParagraphConstraints(width: double.infinity));
  final size = Size(paragraph.maxIntrinsicWidth / sample.length, paragraph.height);
  paragraph.dispose();
  return size;
}

/// How many columns fit in [width] pixels.
int columnsIn(double width, Size cell) => math.max(1, ((width - terminalPadding.horizontal) / cell.width).floor());

/// The width in pixels the terminal needs for at least [columns] columns
/// (0: just fit), given [available] pixels on screen. Wider than [available]
/// means the user pans sideways.
double terminalWidth({required int columns, required double available, required Size cell}) {
  if (columns <= 0) return available;
  // Half a pixel more, so rounding never costs the last column.
  return math.max(available, columns * cell.width + terminalPadding.horizontal + 0.5);
}

const _secret = r'(password|passphrase|passcode|passwort|kennwort|wachtwoord|senha|contraseña|mot de passe|hasło|пароль|密码|密碼|パスワード|비밀번호|'
    r'verification code|one-time|\bPIN\b|\bOTP\b|\btoken\b|\bsecret\b|\bapi key\b)';

/// Asks with a colon at the end, or starts with the word and asks with a
/// question mark. What is typed may show as asterisks or dots.
final _passwordPrompt = RegExp('($_secret.*[:：]|\\bcode *[:：]|^\\W*((enter|your|the|new|current|old) )*$_secret.*[?？])\\s*[*•●∙·]*\\s*\$', caseSensitive: false);

/// Whether [text], what is before the cursor, asks for a password. What is
/// typed there doesn't show, so it must not show in the keyboard's
/// suggestions either.
bool isPasswordPrompt(String text) => _passwordPrompt.hasMatch(text);

/// Whether the user wrote the question at the end of [text], the text before
/// the cursor ("about the token: "): it is in what they [typed], and the
/// program shows that. What was typed ahead of a prompt doesn't show. They may
/// have typed on already, when the program is slow to show it.
bool isOwnQuestion(String text, String typed) {
  String close(String s) => s.replaceAll(RegExp(r'\s'), ''); // it may wrap
  final shown = close(text);
  return RegExp('[:：?？]').allMatches(typed).any((m) {
    final asked = close(typed.substring(0, m.end));
    // A colon alone may be of a password: every prompt ends with one.
    return asked.length > 1 && shown.endsWith(asked.substring(math.max(0, asked.length - 8)));
  });
}

/// The text before the cursor, with that of the rows above that it goes on
/// from: a long prompt takes more than one on a phone. Within a pane of
/// zellij or tmux, which break the rows themselves, that is between its
/// borders.
String textBeforeCursor(Buffer buffer) {
  bool border(int c) => c == 0x2502 || c == 0x2503 || c == 0x2551; // │ ┃ ║
  bool blank(int c) => c == 0 || c == 0x20;
  final lines = buffer.lines;
  final y = buffer.absoluteCursorY;
  final row = lines[y];
  var x = math.min(buffer.cursorX, row.length);
  // The cursor stays on the last letter of a full row.
  if (x == row.length - 1 && !blank(row.getCodePoint(x))) x++;
  var left = x;
  while (left > 0 && !border(row.getCodePoint(left - 1))) {
    left--;
  }
  var right = x;
  while (right < row.length && !border(row.getCodePoint(right))) {
    right++;
  }
  var text = row.getText(left, x);
  for (var above = y - 1; above >= math.max(0, y - 4) && right - left > 1; above--) {
    final line = lines[above];
    // Full to its end, but for the space that may be there or a wide letter
    // that didn't fit.
    if (line.length < right || blank(line.getCodePoint(right - 1)) && blank(line.getCodePoint(right - 2))) break;
    text = line.getText(left, right) + text;
  }
  return text;
}

/// Whether [data], about to go to the server, is a mouse report.
bool isMouseReport(String data) => data.startsWith('\x1b[<') || data.startsWith('\x1b[M');

/// Whether [data] is a mouse report of the wheel, not of a button.
bool isWheelReport(String data) {
  if (data.startsWith('\x1b[M')) return data.length > 3 && (data.codeUnitAt(3) - 32) & 64 != 0;
  final button = RegExp(r'^\x1b\[<(\d+);').firstMatch(data);
  return button != null && int.parse(button[1]!) & 64 != 0;
}

/// Whether [data] is the terminal answering a program's query by itself:
/// device attributes (ESC [ ? … c), cursor position (ESC [ row ; col R),
/// status (ESC [ 0 n), window size (ESC [ 8 ; rows ; cols t, and the other
/// window reports ending in t), or an OSC or DCS reply (ended by ST or BEL:
/// Alt+] and Alt+P alone are ESC ] and ESC P).
bool isAutomaticReply(String data) =>
    RegExp(r'^\x1b\[[?>]?[0-9;]*c$').hasMatch(data) ||
    RegExp(r'^\x1b\[[0-9]+;[0-9]+R$').hasMatch(data) ||
    RegExp(r'^\x1b\[[0-9;]+t$').hasMatch(data) ||
    data == '\x1b[0n' ||
    ((data.startsWith('\x1b]') || data.startsWith('\x1bP')) &&
        data.length > 3 &&
        (data.endsWith('\x1b\\') || data.endsWith('\x07')));

/// Whether [data] is a mouse report, a bracketed paste or an automatic reply
/// rather than something typed: sticky Ctrl and Alt must leave those alone.
bool isTerminalReport(String data) =>
    isMouseReport(data) || data.startsWith('\x1b[200~') || isAutomaticReply(data);

/// A mouse report for button [code] at the 0-based cell [at], in the
/// encoding the program asked for; null if it can't be encoded.
String? mouseReport(int code, CellOffset at, MouseReportMode mode, {bool release = false}) {
  final x = at.x + 1;
  final y = at.y + 1;
  switch (mode) {
    case MouseReportMode.sgr:
      return '\x1b[<$code;$x;$y${release ? 'm' : 'M'}';
    case MouseReportMode.urxvt:
      return '\x1b[${32 + (release ? 3 : code)};$x;${y}M';
    case MouseReportMode.normal:
    case MouseReportMode.utf:
      final limit = mode == MouseReportMode.normal ? 223 : 2015;
      if (x > limit || y > limit) return null;
      return '\x1b[M${String.fromCharCodes([32 + (release ? 3 : code), 32 + x, 32 + y])}';
  }
}

/// Mouse handling for a touch screen: taps and swipes, reported the way
/// programs read them.
///
/// * When a full-screen program (zellij, tmux, vim, less, htop) has turned
///   on mouse reporting, xterm turns a swipe into one mouse-wheel event per
///   line the finger moves. Those programs scroll three lines (tmux: five)
///   per wheel event, so the text would run three to five times faster than
///   the finger, and a fling would race through the scrollback. This passes
///   on one wheel event per [linesPerWheel] lines of finger travel (the
///   first one at once, so a short swipe still scrolls).
/// * xterm.dart reports the wheel as buttons 68 and 69, which programs read
///   as the wheel with Shift held (tmux has no binding for that, vim scrolls
///   a page); the wheel is 64 and 65. And in the oldest encoding it puts
///   clicks one row too low. Wheel and left-button reports are written here.
class TouchWheelMouseHandler implements TerminalMouseHandler {
  TouchWheelMouseHandler({this.linesPerWheel = 3, this.inner = defaultMouseHandler});

  final int linesPerWheel;
  final TerminalMouseHandler inner;

  TerminalMouseButton? _direction;
  int _lines = 0;
  CellOffset? _touch;

  /// A finger touched the terminal at [cell] (as the view's getCellOffset
  /// gives it). The wheel events of this swipe are reported there (xterm
  /// would report them at a cell computed from the screen position, rows
  /// too low), and its first one goes out at once.
  void touchStarted(CellOffset cell) {
    _touch = cell;
    _direction = null;
    _lines = 0;
  }

  /// A mouse with a wheel (Bluetooth, say) scrolled with its pointer over
  /// [cell]: its wheel events are reported there, not where a finger last
  /// touched.
  void pointerAt(CellOffset cell) => _touch = cell;

  /// [at] counts rows from the top of the scrollback; programs count from
  /// the top of the screen. Null for a row above the screen (the view is
  /// scrolled back): the program has no such row, so nothing is reported
  /// and a tap there is a plain tap.
  static CellOffset? _onScreen(CellOffset at, TerminalState state) {
    if (state is! Terminal) return at;
    final top = state.buffer.lines.length - state.viewHeight;
    if (at.y < top) return null;
    return CellOffset(at.x, math.min(at.y - top, state.viewHeight - 1));
  }

  static String? _report(int code, CellOffset at, TerminalState state, {bool release = false}) {
    final cell = _onScreen(at, state);
    return cell == null ? null : mouseReport(code, cell, state.mouseReportMode, release: release);
  }

  @override
  String? call(TerminalMouseEvent event) {
    final state = event.state;
    final down = event.buttonState == TerminalMouseButtonState.down;
    final button = event.button;
    if (button.isWheel) {
      if (!down || !state.mouseMode.reportScroll) return null;
      if (button != _direction) {
        _direction = button;
        _lines = 0;
      }
      final send = _lines % linesPerWheel == 0;
      _lines++;
      if (!send) return null;
      final code = switch (button) {
        TerminalMouseButton.wheelUp => 64,
        TerminalMouseButton.wheelDown => 65,
        TerminalMouseButton.wheelLeft => 66,
        _ => 67,
      };
      return _report(code, _touch ?? event.position, state);
    }
    if (button == TerminalMouseButton.left) {
      return switch (state.mouseMode) {
        MouseMode.none => null,
        // Only presses are reported in this mode.
        MouseMode.clickOnly => down ? _report(0, event.position, state) : null,
        _ => _report(0, event.position, state, release: !down),
      };
    }
    return inner(event);
  }
}

/// Scroll physics that take a drag only when there is something to scroll.
///
/// Flutter's default also takes it while the position is away from 0, and
/// decides only when the content's size changes. A shell with some
/// scrollback leaves the terminal's own scroller there when zellij or vim
/// switches to the alternate screen (which has none), so that scroller went
/// on taking every up-down swipe, overscrolling, and the swipe never reached
/// the program as mouse-wheel events.
class OnlyWhenScrollablePhysics extends ScrollPhysics {
  const OnlyWhenScrollablePhysics({super.parent});

  @override
  OnlyWhenScrollablePhysics applyTo(ScrollPhysics? ancestor) =>
      OnlyWhenScrollablePhysics(parent: buildParent(ancestor));

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) => position.minScrollExtent != position.maxScrollExtent;

  // Equal when built again from the same parent. A ScrollConfiguration
  // whose physics compare unequal tells every Scrollable below to replace
  // its scroll position, and xterm's scroll view keeps listening to the old
  // one: swipes then stop reaching zellij as wheel events, for good.
  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType && other is OnlyWhenScrollablePhysics && other.parent == parent;

  @override
  int get hashCode => Object.hash(runtimeType, parent);
}

/// xterm's [TerminalView] with the touch handling a phone needs:
///
/// * A tap is passed to the program as a mouse click (zellij: focus a pane
///   or a tab) only once it is certainly a tap: the finger came up quickly
///   without moving, and it didn't just stop a fling. xterm itself would
///   send the press as soon as a finger rested 0.1 s, so the start of a
///   swipe clicked, and the release never followed.
/// * Two fingers pinch the font size. The text is only magnified while the
///   fingers move; the new size is applied once, when they lift, because
///   every size change resizes the server's terminal and zellij redraws.
/// * With [columns] set, the terminal is that many columns wide even if the
///   screen is narrower, and one finger pans sideways. Sideways and up-down
///   swipes are told apart by their first movement, as in any list inside
///   a pager, so the two don't fight.
/// * Text selected by a long press (dragging on selects more) or a double
///   tap can be copied with a button that comes up next to it.
/// * A scroll bar (which can be dragged) shows where you are in the
///   scrollback, and a button jumps back to the end.
///
/// Opening the soft keyboard is left to the caller: with [softKeyboard]
/// false xterm listens to hardware keys only and never asks for the
/// on-screen keyboard, whatever is tapped.
class TouchTerminal extends StatefulWidget {
  const TouchTerminal({
    super.key,
    required this.terminal,
    required this.controller,
    required this.viewKey,
    required this.focusNode,
    required this.fontSize,
    required this.onFontSize,
    this.columns = 0,
    this.softKeyboard = false,
    this.suggestions = false,
    this.onPlainTap,
    this.onUnscrollableSwipe,
    this.onCopy,
  });

  final Terminal terminal;
  final TerminalController controller;
  final GlobalKey<TerminalViewState> viewKey;
  final FocusNode focusNode;
  final double fontSize;

  /// Called with the new font size when a pinch ends.
  final ValueChanged<double> onFontSize;

  /// At least this many columns, panning sideways if needed; 0 fits the
  /// screen.
  final int columns;

  /// Whether the terminal takes input from the on-screen keyboard.
  final bool softKeyboard;

  /// Whether the on-screen keyboard may suggest words and take swipes.
  final bool suggestions;

  /// A tap that no program took as a mouse click.
  final VoidCallback? onPlainTap;

  /// An up or down swipe in a full-screen program that takes neither
  /// mouse-wheel events nor scrolls by itself (less, vim, tmux with the
  /// mouse off), so the swipe does nothing.
  final VoidCallback? onUnscrollableSwipe;

  /// The user copies the text selected.
  final ValueChanged<String>? onCopy;

  @override
  State<TouchTerminal> createState() => TouchTerminalState();
}

class TouchTerminalState extends State<TouchTerminal> {
  final _vertical = ScrollController();
  final _horizontal = ScrollController();

  /// Scrollables (by context) that are being dragged or are flinging.
  final _scrolling = <BuildContext>{};
  bool _showJump = false;
  Size _cell = const Size(8, 17);
  double _available = 0;

  // One finger: a tap candidate.
  final _pointers = <int, Offset>{};
  Offset? _start;
  bool _tap = false;
  bool _swiped = false;
  Timer? _longPress;

  /// A tap would only put away the text selected.
  bool _deselect = false;

  // Two fingers: a pinch.
  double? _span0;
  double _font0 = 14;
  bool _pinching = false;
  double _scale = 1;
  Offset _focal = Offset.zero;

  /// The text selected, as it was then: a program may draw something else
  /// in its place, or move it, before it is copied.
  String? get selected => _selected;
  String? _selected;

  /// The same, with the rows as they were on screen, to tell whether they
  /// have changed since.
  String? _asShown;
  bool _marked = false;
  bool _unmarking = false;

  /// The bar to copy it is at the top, as the text is further down.
  bool _copyAtTop = false;

  void _onSelection() {
    final range = widget.controller.selection;
    if (range == null) {
      if (!_unmarking && _selected != null) setState(() => _selected = null);
      return;
    }
    _marked = true;
    final text = textOf(widget.terminal.buffer, range);
    setState(() {
      _selected = text.trim().isEmpty ? null : text;
      _asShown = _selected == null ? null : textOf(widget.terminal.buffer, range, asShown: true);
      _placeCopyBar();
    });
    _uncoverCopyBar(); // a double tap selects after the finger is up
  }

  /// Puts away a message that would cover the bar: "Copied", from just
  /// before.
  void _uncoverCopyBar() {
    if (_pointers.isEmpty && _selected != null) ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
  }

  /// The program drew something: if that changed what is marked, the mark
  /// goes, as it would be on other text than is copied.
  void _onDrawn() {
    if (_selected == null || !_marked || _pointers.isNotEmpty) return;
    final range = widget.controller.selection;
    if (range != null && textOf(widget.terminal.buffer, range, asShown: true) == _asShown) return;
    _marked = false;
    _unmarking = true;
    widget.controller.clearSelection();
    _unmarking = false;
  }

  /// Nothing is selected any more.
  void clearSelected() {
    widget.controller.clearSelection();
    if (_selected != null) setState(() => _selected = null);
  }

  /// A hardware keyboard's shortcut copies the same text as the bar.
  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final apple = defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS;
    final shortcut = apple
        ? const SingleActivator(LogicalKeyboardKey.keyC, meta: true)
        : const SingleActivator(LogicalKeyboardKey.keyC, control: true, shift: true);
    final text = _selected;
    if (text == null || !shortcut.accepts(event, HardwareKeyboard.instance)) return KeyEventResult.ignored;
    widget.onCopy?.call(text);
    return KeyEventResult.handled;
  }

  void _placeCopyBar() {
    final range = widget.controller.selection;
    final render = widget.viewKey.currentState?.renderTerminal;
    if (range == null || render == null) return;
    final n = range.normalized;
    final middle = (render.getOffset(n.begin).dy + render.getOffset(n.end).dy + _cell.height) / 2;
    _copyAtTop = middle > render.size.height / 2;
  }

  /// The scroll behaviour below this widget. Made here, not in [build], so
  /// that a rebuild (Ctrl, the keyboard, a pinch, the width) hands the
  /// Scrollables the same behaviour: a changed one replaces their scroll
  /// positions, which xterm's scroll view doesn't follow (see
  /// [OnlyWhenScrollablePhysics]).
  late ScrollBehavior _behavior;

  @override
  void initState() {
    super.initState();
    _vertical.addListener(_updateJump);
    widget.controller.addListener(_onSelection);
    widget.terminal.addListener(_onDrawn);
    SoftKeyboard.isGboard.addListener(_onKeyboardChanged);
  }

  void _onKeyboardChanged() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final parent = ScrollConfiguration.of(context);
    _behavior = parent.copyWith(
      scrollbars: false,
      // A pinch moves the fingers apart, not up or down: averaging them
      // keeps it from scrolling the terminal too.
      multitouchDragStrategy: MultitouchDragStrategy.averageBoundaryPointers,
      physics: OnlyWhenScrollablePhysics(parent: parent.getScrollPhysics(context)),
    );
  }

  @override
  void dispose() {
    _longPress?.cancel();
    widget.controller.removeListener(_onSelection);
    widget.terminal.removeListener(_onDrawn);
    SoftKeyboard.isGboard.removeListener(_onKeyboardChanged);
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  /// Whether the view is wider than the screen (it pans sideways).
  bool get isPanning => _horizontal.hasClients && _horizontal.position.maxScrollExtent > 0;

  /// After typing, brings the cursor into view if the terminal is panned
  /// away from it.
  void revealCursor() {
    if (!isPanning) return;
    final p = _horizontal.position;
    final x = terminalPadding.left + widget.terminal.buffer.cursorX * _cell.width;
    if (x >= p.pixels + _cell.width && x + 2 * _cell.width <= p.pixels + p.viewportDimension) return;
    p.jumpTo((x - p.viewportDimension / 2).clamp(0.0, p.maxScrollExtent));
  }

  void _updateJump() {
    final p = _vertical.position;
    final show = p.maxScrollExtent - p.pixels > p.viewportDimension / 2;
    if (show != _showJump) setState(() => _showJump = show);
  }

  void _jumpToEnd() {
    if (_vertical.hasClients) _vertical.jumpTo(_vertical.position.maxScrollExtent);
  }

  bool _onScroll(ScrollNotification n) {
    final context = n.context;
    if (context == null) return false;
    if (n is ScrollStartNotification) _scrolling.add(context);
    if (n is ScrollEndNotification) _scrolling.remove(context);
    return false;
  }

  // ---------------------------------------------------------------- pointers

  /// The cell under [global], and the terminal's touch-aware mouse handler.
  (CellOffset, TouchWheelMouseHandler)? _cellFor(Offset global) {
    final view = widget.viewKey.currentState;
    final handler = widget.terminal.mouseHandler;
    if (view == null || handler is! TouchWheelMouseHandler) return null;
    final render = view.renderTerminal;
    return (render.getCellOffset(render.globalToLocal(global)), handler);
  }

  void _signal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final at = _cellFor(e.position);
    at?.$2.pointerAt(at.$1);
  }

  void _down(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 1) {
      final at = _cellFor(e.position);
      at?.$2.touchStarted(at.$1);
      _scrolling.removeWhere((c) => !c.mounted);
      _start = e.localPosition;
      _swiped = false;
      // Touching a list that is still flinging only stops it, and a tap
      // that clears a selection is just that.
      _tap = _scrolling.isEmpty && widget.controller.selection == null && _selected == null;
      _deselect = _selected != null;
      _longPress?.cancel();
      _longPress = Timer(kLongPressTimeout, () => _tap = _deselect = false);
    } else {
      _tap = _deselect = false;
      if (_pointers.length == 2) {
        _span0 = _span();
        _font0 = widget.fontSize;
      }
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 1) {
      final start = _start;
      if (start == null) return;
      final d = e.localPosition - start;
      if (d.distance <= kTouchSlop) return;
      _tap = _deselect = false;
      if (!_swiped && d.dy.abs() > d.dx.abs()) {
        _swiped = true;
        final t = widget.terminal;
        if (t.isUsingAltBuffer && !t.mouseMode.reportScroll) widget.onUnscrollableSwipe?.call();
      }
    } else if (_span0 != null) {
      final span = _span();
      if (!_pinching && (span - _span0!).abs() < kTouchSlop) return;
      final points = _pointers.values.take(2).toList();
      setState(() {
        _pinching = true;
        _scale = (span / _span0!).clamp(minFontSize / _font0, maxFontSize / _font0);
        _focal = (points[0] + points[1]) / 2;
      });
    }
  }

  void _up(PointerEvent e) {
    final start = _start;
    final tap = e is PointerUpEvent &&
        _pointers.length == 1 &&
        _tap &&
        start != null &&
        (e.localPosition - start).distance <= kTouchSlop;
    _pointers.remove(e.pointer);
    if (tap) _click(e.position);
    if (e is PointerUpEvent && _deselect && _pointers.isEmpty) clearSelected();
    if (_pointers.isEmpty) {
      if (_selected != null) {
        setState(_uncoverCopyBar); // the bar shows now
      } else if (widget.controller.selection != null) {
        // Only blanks, after a press that slid a little: with nothing to
        // copy, the next tap must not be taken as one to put it away.
        widget.controller.clearSelection();
      }
    }
    if (_pointers.length < 2) {
      if (_pinching) _endPinch();
      _span0 = null;
    }
    if (_pointers.isEmpty) {
      _start = null;
      _longPress?.cancel();
    }
  }

  double _span() {
    final points = _pointers.values.take(2).toList();
    return (points[0] - points[1]).distance;
  }

  /// A tap: a mouse click for a program that asked for the mouse.
  void _click(Offset global) {
    final view = widget.viewKey.currentState;
    if (view == null) return;
    final render = view.renderTerminal;
    final cell = render.getCellOffset(render.globalToLocal(global));
    final t = widget.terminal;
    if (t.mouseInput(TerminalMouseButton.left, TerminalMouseButtonState.down, cell)) {
      t.mouseInput(TerminalMouseButton.left, TerminalMouseButtonState.up, cell);
    } else {
      widget.onPlainTap?.call();
    }
  }

  double get _pinchedFont => (_font0 * _scale).roundToDouble().clamp(minFontSize, maxFontSize);

  void _endPinch() {
    final size = _pinchedFont;
    setState(() {
      _pinching = false;
      _scale = 1;
    });
    if (size != widget.fontSize) widget.onFontSize(size);
  }

  // ------------------------------------------------------------------- build

  bool _isScrollback(ScrollNotification n) =>
      n.metrics.axis == Axis.vertical && n.metrics.maxScrollExtent.isFinite && n.metrics.minScrollExtent.isFinite;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    _cell = terminalCellSize(widget.fontSize, scaler);

    Widget terminal = LayoutBuilder(
      builder: (context, constraints) {
        _available = constraints.maxWidth;
        final width = terminalWidth(columns: widget.columns, available: _available, cell: _cell);
        final wide = width > _available;
        return Scrollbar(
          controller: _vertical,
          interactive: true,
          notificationPredicate: _isScrollback,
          child: Scrollbar(
            controller: _horizontal,
            thumbVisibility: wide,
            notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
            child: SingleChildScrollView(
              controller: _horizontal,
              scrollDirection: Axis.horizontal,
              physics: wide ? const ClampingScrollPhysics() : const NeverScrollableScrollPhysics(),
              child: SizedBox(
                width: width,
                height: constraints.maxHeight,
                child: TerminalView(
                  widget.terminal,
                  key: widget.viewKey,
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  scrollController: _vertical,
                  autofocus: true,
                  hardwareKeyboardOnly: !widget.softKeyboard,
                  onKeyEvent: _onKey,
                  theme: TerminalThemes.defaultTheme,
                  textStyle: TerminalStyle(fontSize: widget.fontSize),
                  padding: terminalPadding,
                  deleteDetection: true,
                  suggestions: widget.suggestions,
                  // In a text field Gboard corrects words when a space
                  // follows, though it is asked not to; in one for web
                  // addresses it suggests and takes swipes, but corrects
                  // nothing. Others may suggest nothing there, as Android's
                  // own keyboard, which corrects nothing in a text field.
                  suggestionsType: SoftKeyboard.isGboard.value ? TextInputType.url : TextInputType.text,
                  // Never turn swipes into arrow keys: in tmux or screen with
                  // the mouse off they would reach the shell or the agent and
                  // scroll through its prompt history, so a later Enter would
                  // run something else.
                  simulateScroll: false,
                ),
              ),
            ),
          ),
        );
      },
    );

    // Always there (the identity when not pinching), so starting a pinch
    // doesn't rebuild the terminal and lose the scroll positions.
    terminal = Transform(
      transform: _pinching
          ? (Matrix4.translationValues(_focal.dx, _focal.dy, 0)
            ..multiply(Matrix4.diagonal3Values(_scale, _scale, 1))
            ..multiply(Matrix4.translationValues(-_focal.dx, -_focal.dy, 0)))
          : Matrix4.identity(),
      child: terminal,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: Listener(
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            onPointerSignal: _signal,
            child: ScrollConfiguration(
              behavior: _behavior,
              child: ClipRect(child: terminal),
            ),
          ),
        ),
        if (_pinching)
          IgnorePointer(
            child: Center(
              child: _Badge(
                '${_pinchedFont.round()} pt · '
                '${math.max(widget.columns, columnsIn(_available, terminalCellSize(_pinchedFont, scaler)))} columns',
              ),
            ),
          ),
        if (_selected case final text? when _pointers.isEmpty)
          Align(
            alignment: _copyAtTop ? Alignment.topCenter : Alignment.bottomCenter,
            child: _CopyBar(text, onCopy: () => widget.onCopy?.call(text), onClose: clearSelected),
          ),
        if (_showJump && !_pinching)
          Positioned(
            right: 12,
            bottom: 12,
            child: IconButton.filled(
              tooltip: 'Jump to the end',
              style: IconButton.styleFrom(
                backgroundColor: TerminalColors.key.withValues(alpha: 0.92),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.keyboard_double_arrow_down),
              onPressed: _jumpToEnd,
            ),
          ),
      ],
    );
  }
}

/// Offers to copy the text selected.
class _CopyBar extends StatelessWidget {
  const _CopyBar(this.text, {required this.onCopy, required this.onClose});

  final String text;
  final VoidCallback onCopy;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Padding(
        // At the right is the button that jumps to the end: beside this bar
        // or, on a small screen or with large letters, below it.
        padding: MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 300
            ? const EdgeInsets.fromLTRB(8, 8, 8, 68)
            : const EdgeInsets.symmetric(horizontal: 64, vertical: 8),
        child: Material(
          color: TerminalColors.bar,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: const BorderSide(color: TerminalColors.accent),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 16),
              Flexible(
                child: Text(
                  beginningOf(text, most: 60),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(48, 48)),
                icon: const Icon(Icons.content_copy, size: 18),
                label: const Text('Copy'),
                onPressed: onCopy,
              ),
              IconButton(
                tooltip: 'Deselect',
                color: Colors.white70,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.close, size: 18),
                onPressed: onClose,
              ),
            ],
          ),
        ),
      );
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: TerminalColors.bar.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: TerminalColors.accent),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 16)),
        ),
      );
}
