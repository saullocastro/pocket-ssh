import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

const types = {
  'text': TextInputType.text,
  'url': TextInputType.url,
  'email': TextInputType.emailAddress,
  'name': TextInputType.name,
  'address': TextInputType.streetAddress,
  'multiline': TextInputType.multiline,
};

void main() => runApp(const MaterialApp(home: _Types()));

class _Types extends StatefulWidget {
  const _Types();
  @override
  State<_Types> createState() => _TypesState();
}

class _TypesState extends State<_Types> {
  int n = -1;
  Terminal terminal = Terminal();
  GlobalKey<TerminalViewState> view = GlobalKey();

  void next() {
    n++;
    final t = terminal = Terminal();
    final v = view = GlobalKey();
    t.onOutput = (data) {
      v.currentState?.forgetTyped(evenTyping: data.contains(RegExp(r'[\r\n]')));
      debugPrint('PHONE SENT ${jsonEncode(data)}');
      t.write(data.replaceAll('\x7f', '\b \b').replaceAll('\r', '\r\n> '));
    };
    debugPrint('PHONE TYPE ${types.keys.elementAt(n % types.length)}');
    setState(() {});
    Future<void>.delayed(const Duration(seconds: 1), () => v.currentState?.requestKeyboard());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            SizedBox(height: 100, width: double.infinity, child: ElevatedButton(onPressed: next, child: Text('NEXT $n'))),
            if (n >= 0)
              Expanded(
                child: TerminalView(
                  terminal,
                  key: view,
                  keyboardType: types.values.elementAt(n % types.length),
                  suggestions: true,
                  deleteDetection: true,
                ),
              ),
          ]),
        ),
      );
}
