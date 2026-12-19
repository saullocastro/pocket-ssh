import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

/// The row of keys a phone keyboard lacks: Esc, Tab, Ctrl, Alt, arrows, etc.
/// Ctrl and Alt are "sticky": tap once and they apply to the next key.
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
    final keys = <Widget>[
      _Key('Esc', onTap: () => onKey(TerminalKey.escape)),
      _Key('Tab', onTap: () => onKey(TerminalKey.tab)),
      _Key('⇧Tab', onTap: () => onText('\x1b[Z')),
      _Key('Ctrl', active: ctrl, onTap: onToggleCtrl),
      _Key('Alt', active: alt, onTap: onToggleAlt),
      _Key('←', onTap: () => onKey(TerminalKey.arrowLeft), repeat: true),
      _Key('↑', onTap: () => onKey(TerminalKey.arrowUp), repeat: true),
      _Key('↓', onTap: () => onKey(TerminalKey.arrowDown), repeat: true),
      _Key('→', onTap: () => onKey(TerminalKey.arrowRight), repeat: true),
      for (final s in const ['/', '-', '|', '~', '_', ':', '*', '&', '>', '<', r'$', '"', "'", '`', '\\'])
        _Key(s, onTap: () => onText(s)),
      _Key('Home', onTap: () => onKey(TerminalKey.home)),
      _Key('End', onTap: () => onKey(TerminalKey.end)),
      _Key('PgUp', onTap: () => onKey(TerminalKey.pageUp)),
      _Key('PgDn', onTap: () => onKey(TerminalKey.pageDown)),
      _Key('Del', onTap: () => onKey(TerminalKey.delete)),
      for (final (i, k) in const [
        TerminalKey.f1, TerminalKey.f2, TerminalKey.f3, TerminalKey.f4,
        TerminalKey.f5, TerminalKey.f6, TerminalKey.f7, TerminalKey.f8,
        TerminalKey.f9, TerminalKey.f10, TerminalKey.f11, TerminalKey.f12,
      ].indexed)
        _Key('F${i + 1}', onTap: () => onKey(k)),
    ];

    return Material(
      color: const Color(0xFF1E1E1E),
      child: SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          children: keys,
        ),
      ),
    );
  }
}

class _Key extends StatefulWidget {
  const _Key(this.label, {required this.onTap, this.active = false, this.repeat = false});

  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool repeat;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  bool _down = false;
  bool _holding = false;

  // Arrow keys repeat while held, like a real keyboard.
  Future<void> _startRepeat() async {
    _holding = true;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    while (_holding && mounted) {
      widget.onTap();
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  @override
  Widget build(BuildContext context) {
    final highlight = widget.active || _down;
    // A plain GestureDetector (not a button) so tapping a key never takes
    // focus away from the terminal and never hides the soft keyboard.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      onLongPressStart: widget.repeat ? (_) => _startRepeat() : null,
      onLongPressEnd: widget.repeat
          ? (_) {
              _holding = false;
              setState(() => _down = false);
            }
          : null,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        constraints: const BoxConstraints(minWidth: 40),
        decoration: BoxDecoration(
          color: highlight ? const Color(0xFF43A047) : const Color(0xFF333333),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          widget.label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
