import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocket_ssh/services/soft_keyboard.dart';
import 'package:pocket_ssh/widgets/touch_terminal.dart';
import 'package:xterm/xterm.dart';

/// The terminal with the on-screen keyboard open and a program that only
/// echoes, for tool/phone_check.py: what would go to the server is logged.
void main() {
  _Binding();
  runApp(const MaterialApp(home: _Check()));
}

/// Logs what the keyboard tells the app.
class _Binding extends WidgetsFlutterBinding {
  @override
  BinaryMessenger createBinaryMessenger() => _Messenger(super.createBinaryMessenger());
}

class _Messenger implements BinaryMessenger {
  _Messenger(this._real);
  final BinaryMessenger _real;

  static void _log(String channel, ByteData? data) {
    // Letters come as the first; Enter, and with some keyboards Backspace, as the second.
    if (!const ['flutter/textinput', 'flutter/keyevent'].contains(channel) || data == null) return;
    debugPrint('PHONE HEARD ${utf8.decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes))}');
  }

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel == SystemChannels.textInput.name) {
      final call = SystemChannels.textInput.codec.decodeMethodCall(message);
      if (call.method == 'TextInput.setClient') {
        final type = ((call.arguments as List)[1] as Map)['inputType'] as Map;
        debugPrint('PHONE FIELD ${type['name']}');
      }
    }
    return _real.send(channel, message);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      _real.setMessageHandler(channel, handler == null ? null : (message) {
        _log(channel, message);
        return handler(message);
      });

  @override
  // ignore: deprecated_member_use
  Future<void> handlePlatformMessage(String channel, ByteData? data, void Function(ByteData?)? callback) =>
      // ignore: deprecated_member_use
      _real.handlePlatformMessage(channel, data, callback);
}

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
    SoftKeyboard.isGboard.addListener(() => debugPrint('PHONE GBOARD ${SoftKeyboard.isGboard.value}'));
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
