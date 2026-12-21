// Renders the store screenshots from the real screens, against the local test
// server with a demo shell session. Not part of the normal test run:
//
//   python3 tool/screenshots/make_fonts.py     # once; needs fonttools
//   POCKET_SSH_TEST_PYTHON=.venv/bin/python \
//     flutter test tool/screenshots/screenshots_test.dart
//
// writes fastlane/metadata/android/en-US/images/phoneScreenshots/*.png.
// The terminal shows the server's name: for the published pictures, map
// lab.example.org to 127.0.0.1 in /etc/hosts, then add
// SCREENSHOT_HOST=lab.example.org SCREENSHOT_PORT=22 (port 22 needs root).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocket_ssh/main.dart';
import 'package:pocket_ssh/models/host.dart';
import 'package:pocket_ssh/screens/host_edit_screen.dart';
import 'package:pocket_ssh/screens/terminal_screen.dart';

const out = 'fastlane/metadata/android/en-US/images/phoneScreenshots';
final hostName = Platform.environment['SCREENSHOT_HOST'] ?? '127.0.0.1';
final _shotKey = GlobalKey();

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(File(f).readAsBytes().then((b) => ByteData.sublistView(b)));
  }
  await loader.load();
}

void main() {
  final python = Platform.environment['POCKET_SSH_TEST_PYTHON'];
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Process server;
  late int port;
  final storage = <String, String>{};

  setUpAll(() async {
    if (python == null) return;
    final flutterRoot = Platform.environment['FLUTTER_ROOT'] ??
        File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
    final fonts = '$flutterRoot/bin/cache/artifacts/material_fonts';
    // Roboto with the arrow symbols added, if make_fonts.py has been run.
    final withArrows = Directory('build/screenshot_fonts').existsSync();
    await loadFont('Roboto', [
      for (final w in ['Regular', 'Medium', 'Bold'])
        withArrows ? 'build/screenshot_fonts/Roboto-$w.ttf' : '$fonts/Roboto-$w.ttf',
    ]);
    await loadFont('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
    await loadFont('monospace', ['/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf']);

    // The server's files, as an agent's study might leave them.
    root = await Directory.systemTemp.createTemp('pocket_ssh_shots');
    final when = DateTime(2026, 12, 19, 21, 14);
    final study = '${root.path}/studies/buckling';
    for (final d in ['studies/buckling/configs', 'studies/buckling/results/run1']) {
      await Directory('${root.path}/$d').create(recursive: true);
    }
    final files = {
      'notes.md': 2400,
      'run_study.py': 8800,
      'config.yaml': 640,
      'summary.pdf': 412000,
      'mesh.vtu': 31500000,
    };
    for (final e in files.entries) {
      await File('$study/${e.key}').writeAsBytes(List.filled(e.value, 46));
    }
    for (final e in root.listSync(recursive: true)) {
      if (e is File) await e.setLastModified(when);
    }
    for (final e in [...root.listSync(recursive: true).whereType<Directory>(), root]) {
      await Process.run('touch', ['-d', '2026-12-19 21:14', e.path]);
    }

    server = await Process.start(python, [
      'test/fixtures/sftp_server.py',
      root.path,
      '--demo',
      'tool/screenshots/demo_session.txt',
      '--port',
      Platform.environment['SCREENSHOT_PORT'] ?? '0',
    ]);
    var key = '';
    final ready = Completer<void>();
    server.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      if (l.startsWith('HOSTKEY ')) key = l.substring(8);
      if (l.startsWith('PORT ') && !ready.isCompleted) {
        port = int.parse(l.substring(5));
        storage['known_hosts_v1'] = '${SSHKnownHosts.hostName(hostName, port: port)} $key\n';
        ready.complete();
      }
    });
    server.stderr.transform(utf8.decoder).listen(stderr.write);
    await ready.future.timeout(const Duration(seconds: 20));
  });

  tearDownAll(() async {
    if (python == null) return;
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
      if (call.method == 'readAll') return storage;
      return null;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path);
    messenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/wakelock_plus'), (call) async => null);
  });

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    debugDisableShadows = false; // real shadows, not test outlines
    addTearDown(() => debugDisableShadows = true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  }

  /// Lets real network I/O run, then rebuilds.
  Future<void> settle(WidgetTester tester, {int rounds = 30}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Host demoHost() => Host(
        id: 'demo',
        label: 'lab workstation',
        hostname: hostName,
        port: port,
        username: 'me',
        password: 'pw',
        startupCommand: '',
      );

  /// Saves the screen as a PNG at the phone's full resolution.
  Future<void> shot(WidgetTester tester, String name) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: tester.view.devicePixelRatio);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  Future<NavigatorState> app(WidgetTester tester) async {
    await tester.pumpWidget(RepaintBoundary(key: _shotKey, child: const PocketSshApp()));
    await settle(tester, rounds: 5);
    return tester.state<NavigatorState>(find.byType(Navigator).first);
  }

  testWidgets('1 saved hosts', (tester) async {
    await phone(tester);
    storage['pref_sftp_path_demo'] = '/studies/buckling';
    storage['hosts_v1'] = jsonEncode([
      Host(label: 'lab workstation', hostname: 'lab.example.org', username: 'me',
          startupCommand: 'zellij attach --create study', autoReconnect: true),
      Host(label: 'cluster login node', hostname: 'hpc.example.org', username: 'me',
          startupCommand: 'zellij attach --create main', autoReconnect: true),
      Host(label: 'home server', hostname: '192.168.1.20', port: 2222, username: 'pi'),
    ].map((h) => h.toJson()).toList());
    await app(tester);
    await shot(tester, '1_hosts');
  }, skip: python == null);

  testWidgets('2 terminal', (tester) async {
    await phone(tester);
    final nav = await app(tester);
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => TerminalScreen(host: demoHost()))));
    await settle(tester, rounds: 60);
    await shot(tester, '2_terminal');

    // The compose bar, with a message for the agent.
    await tester.tap(find.byTooltip('Compose bar'));
    await settle(tester, rounds: 5);
    await tester.enterText(find.byType(TextField).last,
        'When the study is done, plot P_cr against thickness, save it as results/pcr.png and tell me the trend.');
    await settle(tester, rounds: 5);
    await shot(tester, '3_compose');
    nav.pop();
    await settle(tester, rounds: 10);
  }, skip: python == null);

  testWidgets('3 files', (tester) async {
    await phone(tester);
    final nav = await app(tester);
    unawaited(nav.push(MaterialPageRoute<void>(
        builder: (_) => TerminalScreen(host: demoHost(), openFiles: true))));
    await settle(tester, rounds: 80);
    await shot(tester, '4_files');
    nav.pop();
    await settle(tester, rounds: 5);
    nav.pop();
    await settle(tester, rounds: 10);
  }, skip: python == null);

  testWidgets('4 host settings', (tester) async {
    await phone(tester);
    final nav = await app(tester);
    unawaited(nav.push(MaterialPageRoute<void>(
        builder: (_) => HostEditScreen(
              host: Host(label: 'lab workstation', hostname: 'lab.example.org', username: 'me',
                  startupCommand: 'zellij attach --create study', autoReconnect: true, keepScreenOn: true),
            ))));
    await settle(tester, rounds: 10);
    await shot(tester, '5_host');
  }, skip: python == null);
}
