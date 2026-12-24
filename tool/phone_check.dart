import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:pocket_ssh/services/soft_keyboard.dart';
import 'package:pocket_ssh/widgets/touch_terminal.dart';
import 'package:xterm/xterm.dart';

/// The terminal with the on-screen keyboard open and a program that only
/// echoes, for tool/phone_check.py: what would go to the server is logged.
void main() => runApp(const MaterialApp(home: _Check()));

class _Check extends StatefulWidget {
  const _Check();

  @override
  State<_Check> createState() => _CheckState();
}

class _CheckState extends State<_Check> with WidgetsBindingObserver {
  final _terminal = Terminal();
  final _controller = TerminalController();
  final _view = GlobalKey<TerminalViewState>();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _terminal.onOutput = (data) {
      // As the app does: anything but typing ends the word.
      _view.currentState?.forgetTyped(evenTyping: data.contains(RegExp(r'[\r\n]')));
      debugPrint('PHONE SENT ${jsonEncode(data)}');
      _terminal.write(data.replaceAll('\x7f', '\b \b').replaceAll('\r', '\r\n> '));
    };
    WidgetsBinding.instance.addObserver(this);
    SoftKeyboard.visible.addListener(didChangeMetrics);
    _terminal.write('> ');
    // Android ignores it until the window has the focus, so until it is there.
    Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!mounted || SoftKeyboard.visible.value) return timer.cancel();
      _view.currentState?.closeKeyboard();
      _view.currentState?.requestKeyboard();
    });
  }

  @override
  void didChangeMetrics() =>
      debugPrint('PHONE KEYBOARD ${SoftKeyboard.visible.value} ${View.of(context).viewInsets.bottom}');

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: TouchTerminal(
            terminal: _terminal,
            controller: _controller,
            viewKey: _view,
            focusNode: _focus,
            fontSize: 16,
            onFontSize: (_) {},
            softKeyboard: true,
            suggestions: true,
          ),
        ),
      );
}
