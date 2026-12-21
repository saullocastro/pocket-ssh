import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocket_ssh/widgets/extra_keys.dart';
import 'package:xterm/xterm.dart';

/// Held keys repeat, and stop when the finger lifts or the system takes the
/// touch away. A repeat that outlived its finger would keep deleting.
void main() {
  Future<List<TerminalKey>> pumpBar(WidgetTester tester) async {
    tester.view.physicalSize = const Size(3000, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final keys = <TerminalKey>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ExtraKeysBar(
              ctrl: false,
              alt: false,
              onToggleCtrl: () {},
              onToggleAlt: () {},
              onKey: keys.add,
              onText: (_) {},
            ),
          ),
        ),
      ),
    );
    return keys;
  }

  Future<int> holdDel(WidgetTester tester, List<TerminalKey> keys, Future<void> Function(TestGesture) release) async {
    final gesture = await tester.startGesture(tester.getCenter(find.text('Del')));
    await tester.pump(const Duration(milliseconds: 600)); // long press starts
    await tester.pump(const Duration(milliseconds: 400)); // repeating
    expect(keys.where((k) => k == TerminalKey.delete).length, greaterThan(2));
    await release(gesture);
    await tester.pump();
    final atRelease = keys.length;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return keys.length - atRelease;
  }

  testWidgets('a held key stops repeating when the finger lifts', (tester) async {
    final keys = await pumpBar(tester);
    expect(await holdDel(tester, keys, (g) => g.up()), 0);
  });

  testWidgets('a held key stops repeating when the system cancels the touch', (tester) async {
    final keys = await pumpBar(tester);
    expect(await holdDel(tester, keys, (g) => g.cancel()), 0);
  });

  testWidgets('a tap sends the key once', (tester) async {
    final keys = await pumpBar(tester);
    await tester.tap(find.text('Del'));
    await tester.pump(const Duration(seconds: 1));
    expect(keys, [TerminalKey.delete]);
  });
}
