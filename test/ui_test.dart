import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocket_ssh/main.dart';
import 'package:pocket_ssh/models/host.dart';
import 'package:pocket_ssh/screens/host_edit_screen.dart';
import 'package:pocket_ssh/services/store.dart';
import 'package:pocket_ssh/version.dart';
import 'package:xterm/xterm.dart';

/// Smoke tests of the screens, rendered with package:material_ui, plus
/// the xterm widget (which still imports package:flutter/material.dart
/// itself) inside a material_ui app.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final storage = <String, String>{};
  var unreadable = 0; // reads of the hosts that fail
  var unwritable = false;

  setUp(() {
    storage.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = (call.arguments as Map?) ?? {};
        final key = args['key'] as String?;
        switch (call.method) {
          case 'read':
            if (key == 'hosts_v1' && unreadable > 0) {
              unreadable--;
              throw PlatformException(code: 'locked');
            }
            return storage[key];
          case 'write':
            if (key == 'hosts_v1' && unwritable) throw PlatformException(code: 'locked');
            storage[key!] = args['value'] as String;
            return null;
          case 'delete':
            storage.remove(key);
            return null;
          case 'containsKey':
            return storage.containsKey(key);
          case 'readAll':
            return storage;
        }
        return null;
      },
    );
  });

  testWidgets('host list shows the empty state and the About dialog', (tester) async {
    await tester.pumpWidget(const PocketSshApp());
    await tester.pumpAndSettle();
    expect(find.text('No saved hosts yet'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text(appVersion), findsOneWidget);
    expect(find.text('Implementation by Claude (Anthropic). Conceptualisation and requirements definition by Saullo G. P. Castro.'), findsOneWidget);
  });

  testWidgets('saved hosts are listed', (tester) async {
    storage['hosts_v1'] = '[{"id":"1","hostname":"example.org","username":"ana"}]';
    await tester.pumpWidget(const PocketSshApp());
    await tester.pumpAndSettle();
    expect(find.text('ana@example.org'), findsWidgets);
  });

  testWidgets('hosts that could not be read for a moment are not lost when one is added', (tester) async {
    storage['hosts_v1'] = '[{"id":"1","hostname":"example.org","username":"ana"}]';
    unreadable = 1;
    await tester.pumpWidget(const PocketSshApp());
    await tester.pumpAndSettle();
    expect(find.text('ana@example.org'), findsNothing);
    await tester.tap(find.text('Add host').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Host name or IP'), 'hpc.example.org');
    await tester.enterText(find.widgetWithText(TextFormField, 'Username'), 'me');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect([for (final h in await Store.loadHosts()) h.hostname], ['example.org', 'hpc.example.org']);
    expect(find.text('ana@example.org'), findsWidgets);
  });

  testWidgets('a host that could not be deleted keeps what is stored for it', (tester) async {
    storage['hosts_v1'] = '[{"id":"1","hostname":"example.org","username":"ana"}]';
    storage['pref_font_1'] = '12';
    await tester.pumpWidget(const PocketSshApp());
    await tester.pumpAndSettle();
    Future<void> delete() async {
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
    }

    unwritable = true;
    await delete();
    expect(find.text('ana@example.org'), findsWidgets);
    expect(storage['pref_font_1'], '12');
    unwritable = false;
    await delete();
    expect(find.text('ana@example.org'), findsNothing);
    expect(storage.containsKey('pref_font_1'), isFalse);
  });

  testWidgets('open sessions are not forgotten because the storage could not be read', (tester) async {
    storage['hosts_v1'] = '[{"id":"1","hostname":"example.org","username":"ana"}]';
    storage['pref_open_sessions'] = '{"ids":["1"],"current":"1"}';
    unreadable = 2; // for the list and for the sessions
    await tester.pumpWidget(const PocketSshApp());
    await tester.pumpAndSettle();
    expect(find.text('Open sessions'), findsNothing);
    expect(storage['pref_open_sessions'], contains('"1"'));
    await tester.pumpWidget(const SizedBox());
  });

  test('a stored message that cannot be made sense of is kept as it is', () async {
    storage['pref_draft_1'] = 'plain text';
    expect(await Store.draft('1'), (text: 'plain text', unsent: '', unsure: false));
  });

  testWidgets('host form saves a new host with keep-screen-on', (tester) async {
    Host? saved;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              saved = await Navigator.of(context).push<Host>(
                MaterialPageRoute(builder: (_) => const HostEditScreen()),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Host name or IP'), 'hpc.example.org');
    await tester.enterText(find.widgetWithText(TextFormField, 'Username'), 'me');
    await tester.tap(find.text('Keep screen on'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved?.hostname, 'hpc.example.org');
    expect(saved?.keepScreenOn, isTrue);
  });

  testWidgets('terminal view renders, takes input and selects text', (tester) async {
    final terminal = Terminal();
    final controller = TerminalController();
    final typed = <String>[];
    terminal.onOutput = typed.add;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TerminalView(terminal, controller: controller, autofocus: true, simulateScroll: false),
      ),
    ));
    terminal.write('hello from the server\r\n');
    await tester.pump();
    expect(terminal.buffer.lines[0].toString(), contains('hello from the server'));

    terminal.textInput('ls');
    expect(typed.join(), 'ls');

    final topLeft = tester.getTopLeft(find.byType(TerminalView));
    await tester.longPressAt(topLeft + const Offset(20, 8)); // on "hello"
    await tester.pumpAndSettle();
    expect(controller.selection, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
