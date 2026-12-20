import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocket_ssh/screens/sftp_screen.dart';

/// The file browser against a local asyncssh server; runs when
/// POCKET_SSH_TEST_PYTHON names a Python that has asyncssh.
void main() {
  final python = Platform.environment['POCKET_SSH_TEST_PYTHON'];
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Process server;
  late SSHClient client;
  final storage = <String, String>{};

  setUpAll(() async {
    if (python == null) return;
    root = await Directory.systemTemp.createTemp('pocket_ssh_ui');
    await Directory('${root.path}/results/run1').create(recursive: true);
    await File('${root.path}/results/summary.md').writeAsString('# done\n');
    await File('${root.path}/notes.txt').writeAsString('x');
    server = await Process.start(python, ['test/fixtures/sftp_server.py', root.path]);
    final port = Completer<int>();
    server.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      if (l.startsWith('PORT ') && !port.isCompleted) port.complete(int.parse(l.substring(5)));
    });
    client = SSHClient(
      await SSHSocket.connect('127.0.0.1', await port.future.timeout(const Duration(seconds: 20))),
      username: 'test',
      onPasswordRequest: () => 'pw',
      onVerifyHostKeyBlob: (_, __, ___) => true,
    );
    await client.authenticated;
  });

  tearDownAll(() async {
    if (python == null) return;
    client.close();
    server.kill();
    await root.delete(recursive: true);
  });

  setUp(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async {
      final args = (call.arguments as Map?) ?? {};
      if (call.method == 'read') return storage[args['key']];
      if (call.method == 'write') storage[args['key'] as String] = args['value'] as String;
      return null;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path);
  });

  /// Lets real network I/O run, then rebuilds.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  testWidgets('browse, open a folder, go up, create a folder', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SftpScreen(hostId: 'h1', hostTitle: 'test@local', client: () => client),
    ));
    await settle(tester);
    expect(find.text('results'), findsOneWidget);
    expect(find.text('notes.txt'), findsOneWidget);

    await tester.tap(find.text('results'));
    await settle(tester);
    expect(find.text('run1'), findsOneWidget);
    expect(find.text('summary.md'), findsOneWidget);
    expect(storage['pref_sftp_path_h1'], '/results');

    await tester.tap(find.byTooltip('Up one folder'));
    await settle(tester);
    expect(find.text('notes.txt'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'plots');
    await tester.tap(find.text('Create'));
    await settle(tester);
    await tester.pumpAndSettle(); // let the dialog close
    expect(find.text('plots'), findsOneWidget);
    await tester.tap(find.text('results'));
    await settle(tester); // leave it in /results for the next test
    expect(Directory('${root.path}/plots').existsSync(), isTrue);
  }, skip: python == null);

  testWidgets('after the terminal reconnects, actions lead to Retry, which picks up the new connection',
      (tester) async {
    SSHClient? current = client;
    await tester.pumpWidget(MaterialApp(
      home: SftpScreen(key: UniqueKey(), hostId: 'h3', hostTitle: 't', client: () => current),
    ));
    await settle(tester);
    expect(find.text('results'), findsOneWidget);

    current = null; // the terminal lost the connection
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'never');
    await tester.tap(find.text('Create'));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(Directory('${root.path}/never').existsSync(), isFalse);

    current = client; // reconnected
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('results'), findsOneWidget);
  }, skip: python == null);

  testWidgets('reopens in the last folder; shows a retry when not connected', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SftpScreen(hostId: 'h1', hostTitle: 'test@local', client: () => client),
    ));
    await settle(tester);
    expect(find.text('summary.md'), findsOneWidget); // in /results, where the last test ended

    await tester.pumpWidget(MaterialApp(
      home: SftpScreen(key: UniqueKey(), hostId: 'h2', hostTitle: 'x', client: () => null),
    ));
    await settle(tester);
    expect(find.text('Retry'), findsOneWidget);
  }, skip: python == null);

  // Last: it freezes the shared server for a moment.
  testWidgets('a server that stops answering leads to Retry and asks the terminal to check the connection',
      (tester) async {
    var suspects = 0;
    await tester.pumpWidget(MaterialApp(
      home: SftpScreen(
        key: UniqueKey(),
        hostId: 'h4',
        hostTitle: 't',
        client: () => client,
        onConnectionSuspect: () => suspects++,
        answerTimeout: const Duration(milliseconds: 300),
      ),
    ));
    await settle(tester);
    expect(find.text('results'), findsOneWidget);

    Process.killPid(server.pid, ProcessSignal.sigstop);
    addTearDown(() => Process.killPid(server.pid, ProcessSignal.sigcont));

    // Opening a folder: the listing gets no answer.
    await tester.tap(find.text('results'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    expect(suspects, 1);

    // Retry: opening SFTP again gets no answer either.
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    expect(suspects, 2);

    Process.killPid(server.pid, ProcessSignal.sigcont);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  }, skip: python == null);
}
