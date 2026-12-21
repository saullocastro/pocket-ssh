import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

import '../theme.dart';

/// Height of the extra-keys row: a full 48 dp touch target.
const extraKeysHeight = 48.0;

/// The row of keys a phone keyboard lacks: Esc, Tab, Ctrl, Alt, arrows, etc.
/// Ctrl and Alt are "sticky": tap once and they apply to the next key.
///
/// The keys never take the focus and never open the on-screen keyboard:
/// they send straight to the terminal.
class ExtraKeysBar extends StatelessWidget {
  const ExtraKeysBar({
    super.key,
    required this.ctrl,
    required this.alt,
    required this.onToggleCtrl,
    required this.onToggleAlt,
    required this.onKey,
    required this.onText,
  });

  final bool ctrl;
  final bool alt;
  final VoidCallback onToggleCtrl;
  final VoidCallback onToggleAlt;
  final void Function(TerminalKey key) onKey;
  final void Function(String text) onText;

  @override
  Widget build(BuildContext context) {
    // Groups, separated by a gap: what Claude Code and zellij use most
    // comes first.
    final groups = <List<Widget>>[
      [
        _Key('Esc', onTap: () => onKey(TerminalKey.escape)),
        _Key('Tab', onTap: () => onKey(TerminalKey.tab)),
        _Key('⇧Tab', semantics: 'Shift Tab', onTap: () => onText('\x1b[Z')),
      ],
      [
        _Key('Ctrl', sticky: true, active: ctrl, onTap: onToggleCtrl),
        _Key('Alt', sticky: true, active: alt, onTap: onToggleAlt),
      ],
      [
        _Key('←', semantics: 'Left', onTap: () => onKey(TerminalKey.arrowLeft), repeat: true),
        _Key('↑', semantics: 'Up', onTap: () => onKey(TerminalKey.arrowUp), repeat: true),
        _Key('↓', semantics: 'Down', onTap: () => onKey(TerminalKey.arrowDown), repeat: true),
        _Key('→', semantics: 'Right', onTap: () => onKey(TerminalKey.arrowRight), repeat: true),
      ],
      [
        for (final s in const ['/', '-', '|', '~', '_', ':', '*', '&', '>', '<', r'$', '"', "'", '`', '\\'])
          _Key(s, onTap: () => onText(s)),
      ],
      [
        _Key('Home', onTap: () => onKey(TerminalKey.home)),
        _Key('End', onTap: () => onKey(TerminalKey.end)),
        _Key('PgUp', semantics: 'Page up', onTap: () => onKey(TerminalKey.pageUp), repeat: true),
        _Key('PgDn', semantics: 'Page down', onTap: () => onKey(TerminalKey.pageDown), repeat: true),
        _Key('Del', semantics: 'Delete', onTap: () => onKey(TerminalKey.delete), repeat: true),
      ],
      [
        for (final (i, k) in const [
          TerminalKey.f1,
          TerminalKey.f2,
          TerminalKey.f3,
          TerminalKey.f4,
          TerminalKey.f5,
          TerminalKey.f6,
          TerminalKey.f7,
          TerminalKey.f8,
          TerminalKey.f9,
          TerminalKey.f10,
          TerminalKey.f11,
          TerminalKey.f12,
        ].indexed)
          _Key('F${i + 1}', onTap: () => onKey(k)),
      ],
    ];

    return Material(
      color: TerminalColors.panel,
      child: SizedBox(
        height: extraKeysHeight,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          children: [
            for (final (i, group) in groups.indexed) ...[if (i > 0) const SizedBox(width: 8), ...group],
          ],
        ),
      ),
    );
  }
}

class _Key extends StatefulWidget {
  const _Key(
    this.label, {
    required this.onTap,
    this.semantics,
    this.active = false,
    this.sticky = false,
    this.repeat = false,
  });

  final String label;
  final String? semantics;
  final VoidCallback onTap;
  final bool active;

  /// Ctrl and Alt: stay on for the next key.
  final bool sticky;
  final bool repeat;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  bool _down = false;
  int _hold = 0; // the current hold; 0 = not held

  // Arrow, paging and Del keys repeat while held, like a real keyboard.
  Future<void> _startRepeat() async {
    final hold = ++_holdCount;
    _hold = hold;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    while (_hold == hold && mounted) {
      widget.onTap();
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  int _holdCount = 0;

  /// Stops repeating. Called when the finger lifts or the system takes the
  /// touch away (the notification shade, a back gesture, a call): a repeat
  /// that outlived its finger would keep deleting or scrolling.
  void _stopRepeat() {
    if (_hold == 0 && !_down) return;
    _hold = 0;
    if (mounted) setState(() => _down = false);
  }

  @override
  void dispose() {
    _hold = 0;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final Color fill = active
        ? TerminalColors.accent
        : _down
        ? TerminalColors.keyPressed
        : TerminalColors.key;
    // A plain GestureDetector (not a button) so tapping a key never takes
    // the focus and never opens or hides the on-screen keyboard. The whole
    // 48 dp tall cell reacts, not only the drawn key.
    return Semantics(
      button: true,
      toggled: widget.sticky ? active : null,
      label: widget.semantics ?? widget.label,
      excludeSemantics: true,
      // The Listener sees every lift and cancel of the finger, also when
      // the long-press recognizer doesn't report one.
      child: Listener(
        onPointerUp: widget.repeat ? (_) => _stopRepeat() : null,
        onPointerCancel: widget.repeat ? (_) => _stopRepeat() : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) {
            setState(() => _down = false);
            widget.onTap();
          },
          onLongPressStart: widget.repeat ? (_) => _startRepeat() : null,
          onLongPressEnd: widget.repeat ? (_) => _stopRepeat() : null,
          onLongPressCancel: widget.repeat ? _stopRepeat : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 80),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              constraints: const BoxConstraints(minWidth: 44),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(8),
                border: widget.sticky && !active
                    ? Border.all(color: TerminalColors.accent.withValues(alpha: 0.5))
                    : null,
              ),
              child: Text(
                widget.label,
                style: TextStyle(
                  color: active ? TerminalColors.onAccent : Colors.white,
                  fontSize: 15,
                  fontWeight: widget.sticky || active ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
