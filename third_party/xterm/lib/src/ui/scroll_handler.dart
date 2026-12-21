import 'package:flutter/widgets.dart';
import 'package:xterm/core.dart';
import 'package:xterm/src/ui/infinite_scroll_view.dart';

/// Handles scrolling gestures in the alternate screen buffer. In alternate
/// screen buffer, the terminal don't have a scrollback buffer, instead, the
/// scroll gestures are converted to escape sequences based on the current
/// report mode declared by the application.
class TerminalScrollGestureHandler extends StatefulWidget {
  const TerminalScrollGestureHandler({
    super.key,
    required this.terminal,
    required this.getCellOffset,
    required this.getLineHeight,
    this.simulateScroll = true,
    required this.child,
  });

  final Terminal terminal;

  /// Returns the cell offset for the pixel offset.
  final CellOffset Function(Offset) getCellOffset;

  /// Returns the pixel height of lines in the terminal.
  final double Function() getLineHeight;

  /// Whether to simulate scroll events in the terminal when the application
  /// doesn't declare it supports mouse wheel events. true by default as it
  /// is the default behavior of most terminals.
  final bool simulateScroll;

  final Widget child;

  @override
  State<TerminalScrollGestureHandler> createState() =>
      _TerminalScrollGestureHandlerState();
}

class _TerminalScrollGestureHandlerState
    extends State<TerminalScrollGestureHandler> {
  /// Whether the application is in alternate screen buffer. If false, then this
  /// widget does nothing.
  var isAltBuffer = false;

  /// The scroll view's offset in pixels at the last scroll event. Used to
  /// determine how many the scroll events should be sent to the terminal.
  ///
  /// Pocket SSH: kept in pixels and turned into lines with the current line
  /// height on each event. Upstream kept a line count, so after a font size
  /// change (a pinch) the next swipe compared lines of two heights and sent
  /// a burst of wheel events, often the wrong way.
  var lastOffset = 0.0;

  /// Pocket SSH: counts the switches between the screens, to key the scroll
  /// view so that it starts anew, at offset 0 like [lastOffset], on each
  /// entry into the alternate screen, even if a program leaves and comes
  /// back before a frame is built (both in one burst from the network).
  var _switches = 0;

  /// This variable tracks the last offset where the scroll gesture started.
  /// Used to calculate the cell offset of the terminal mouse event.
  var lastPointerPosition = Offset.zero;

  @override
  void initState() {
    widget.terminal.addListener(_onTerminalUpdated);
    isAltBuffer = widget.terminal.isUsingAltBuffer;
    super.initState();
  }

  @override
  void dispose() {
    widget.terminal.removeListener(_onTerminalUpdated);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant TerminalScrollGestureHandler oldWidget) {
    if (oldWidget.terminal != widget.terminal) {
      oldWidget.terminal.removeListener(_onTerminalUpdated);
      widget.terminal.addListener(_onTerminalUpdated);
      isAltBuffer = widget.terminal.isUsingAltBuffer;
    }
    super.didUpdateWidget(oldWidget);
  }

  void _onTerminalUpdated() {
    if (isAltBuffer != widget.terminal.isUsingAltBuffer) {
      isAltBuffer = widget.terminal.isUsingAltBuffer;
      // Pocket SSH: the scroll view is made anew, at offset 0, each time the
      // alternate screen comes on. Upstream kept the last offset of the one
      // before, so the first swipe after re-entering zellij or vim sent that
      // many wheel events the wrong way.
      lastOffset = 0;
      _switches++;
      setState(() {});
    }
  }

  /// Send a single scroll event to the terminal. If [simulateScroll] is true,
  /// then if the application doesn't recognize mouse wheel events, this method
  /// will simulate scroll events by sending up/down arrow keys.
  void _sendScrollEvent(bool up) {
    final position = widget.getCellOffset(lastPointerPosition);

    final handled = widget.terminal.mouseInput(
      up ? TerminalMouseButton.wheelUp : TerminalMouseButton.wheelDown,
      TerminalMouseButtonState.down,
      position,
    );

    if (!handled && widget.simulateScroll) {
      widget.terminal.keyInput(
        up ? TerminalKey.arrowUp : TerminalKey.arrowDown,
      );
    }
  }

  ScrollCallback? _scrollCallback;
  int? _scrollCallbackFor;

  /// The same callback for the same view, so a rebuild doesn't lay the
  /// view out again.
  ScrollCallback _onScrollOf(int switches) {
    if (_scrollCallbackFor != switches) {
      _scrollCallbackFor = switches;
      _scrollCallback = (offset) {
        if (switches == _switches) _onScroll(offset);
      };
    }
    return _scrollCallback!;
  }

  void _onScroll(double offset) {
    final lineHeight = widget.getLineHeight();
    final delta = (offset / lineHeight).floor() - (lastOffset / lineHeight).floor();
    lastOffset = offset;

    for (var i = 0; i < delta.abs(); i++) {
      _sendScrollEvent(delta < 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isAltBuffer) {
      return widget.child;
    }

    return Listener(
      onPointerSignal: (event) {
        lastPointerPosition = event.position;
      },
      onPointerDown: (event) {
        lastPointerPosition = event.position;
      },
      child: InfiniteScrollView(
        key: ValueKey(_switches),
        // Pocket SSH: only this view's scrolling counts. Until the next
        // build, the view from before a switch can still report its old
        // offset (a drag or a fling in progress), against the reset one.
        onScroll: _onScrollOf(_switches),
        child: widget.child,
      ),
    );
  }
}
