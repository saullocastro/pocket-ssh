import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocket_ssh/models/host.dart';
import 'package:pocket_ssh/screens/home_screen.dart';
import 'package:pocket_ssh/screens/sftp_screen.dart';
import 'package:pocket_ssh/screens/terminal_screen.dart';
import 'package:pocket_ssh/services/attachments.dart';
import 'package:pocket_ssh/services/sessions.dart';
import 'package:pocket_ssh/services/soft_keyboard.dart';
import 'package:pocket_ssh/services/store.dart';
import 'package:pocket_ssh/theme.dart';
import 'package:pocket_ssh/widgets/touch_terminal.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';
import 'package:xterm/xterm.dart';

/// What the screens below show: a shell with a long scrollback, a program
/// in the alternate screen that asked for the mouse (as zellij does), and
/// one that didn't (as less does).
const screens = {
  'shell': '',
  'mouse': r'\e[?1049h\e[?1000h\e[?1006h\e[2J\e[Hzellij-like screen',
  'alt': r'\e[?1049h\e[2J\e[Hless-like screen',
  'wide': r'$ ',
};

/// An RSA key encrypted with the passphrase "secret".
const encryptedKey = '-----BEGIN RSA PRIVATE KEY-----\nProc-Type: 4,ENCRYPTED\nDEK-Info: AES-128-CBC,DC23CECA21FA8018FAD029E213CBBC97\n\njMEkD5Wc84e6hIbj6BkjHscGnb6szKa1syi9v+QPtauVHordTfi7mGgCsFqZsfHQ\nCHTsabHSh8FjOf3t9v6ZIs+2PNotb6HJo/h/dHmYu7HOpc+8hIuME30NilQSdnpV\nglq8IX2BrBcZombrlg+hLLgRfI8n6aUxg0Y40VUZf/srU6qJ+fKDufqoD5Tp8Itn\nt6g9PSaRkMvUHs2Rp75hqcZ0FN6s1VIWvSsHiA7efxhY4bEzL4dDtMLRTotY65F1\ny850yU0hPcJSU72JLTFtP0O+5e2wTGlJpSNk8Xx6kbNwCP2sFiKf3LL1o9dmqmyz\n4+RATeMQMKReixNJuJxUTTHDiHsbCXGDQmeQKzudogaKX0xVWKx9Dj0ceAgxlu96\nFyH1W9ORVEGQ58bMXBl9LH+gE6JWpwDYmK7AYeUsoUPp5BMCfFqWam48dwhlPHRU\nNeC3ISs5Ab3g2NekG6zThZ1VP+XwhpI/lB893u7/Xu6ZxCACHDisn/Oqi/dRFSjn\nnzO51HB1gqhnzSr+/fOdRWAKSSUvUAtoBNnCk7iGpoldviYH5taB06GJjaThxNsp\nTWJ6GDHoI0hiwWi5/l1NTq6voAb9kIcBdeMlmtuNrvqoVdrOIR4Lf9jfHCISXC3x\nMeuMZgWtxcGuYq5CBzqQU4ldOTN+i0wf4Ve3GkpqLCzooyYliklWTfo0hl+SMSQQ\nYQ6TpUGAhm5SxzyRAl0UP2g5ngsmSUNDZAwIzata8jiU7VA8XfuIZsSTTSpS9S57\nE/r1sC24/UUNGszpbRS6eKEP2P2l6QcTRmgs6APJxRk/Zqul4ERtR4rnMkUrx69G\n5uXY372EL6oGjlpWpJlHUspylShwfq+XRhzFhSoEfNRH7Kqz/VU0go9CEVZ4feBu\n+SxA3OX2Rl0hZBnx5rR+mEP5SKqM6PZsi6rSsF9wFr7/MN41dRNPVyLIkA75zNIs\n8ej9GXdygXxZ1dCbH7OqP+Qh5sXz8qqPJeXMv3SEGsWE/v8ICAvy2E7NeTJ4kdh0\n5CPHVrAVifUi4Nouu9+ijoGqR+MfWmFtaEqO2j3Ne8slt/BWh7OnM8b3/S+XGif1\nBGeqvNhdnIsQ8z+rdUkupgooCSrcYoAosU/ntiaGPIFqr2bpuF3T1wlePZq4PVhV\necQBG5J9rJe5gWyCRxQ2mFCvKncKwa/KUwgmSIlpGOyEbanVoI/rnOMdR+KDjuF4\nQAqylN5RSFpj1+wgIFBZgcP3NlxJ9P1vvNKM/vXJ8Kz6mbfoJ9Vk8jkkSSs7mgVm\nszLLvW/qfUknSv/EA/9vSfmdNomvU2QotLGFZ/EbOIKbAy88ZWFDRM5edwLW+w8J\no0+HkydmQ3TarY23kxybQthKtgMCXii+s50Pc1m6jzrWuNKVLfCKSYPaIsAvMz3Y\nmukvTCeEmR+Fa4x4oSlAWV2ckzMH4V1/13+VZl4oahPYxx1gX+LdBd2ywgf9XiOj\n87Zh1dVvRovPhj1Dv3JKS4PWDZ8UyfKFXdsOI1WXmQXlA4Tj6qdYrsj7cn00qRQz\nMS0UzNvhiMGio/Hw4NuoUcdCTn4BW2+Uf9xTw55mZCSxAXIY4ewtn5w9UCldhg9q\n-----END RSA PRIVATE KEY-----\n\n';

/// A mouse-wheel report (SGR), as zellij asks for: 64 up, 65 down.
final wheel = RegExp(r'\x1b\[<(64|65);\d+;\d+M');

/// A left-button press or release (SGR).
final press = RegExp(r'\x1b\[<0;\d+;\d+M');
final release = RegExp(r'\x1b\[<0;\d+;\d+m');

/// Records what the app asks of the platform's keep-screen-on flag.
class FakeWakelock extends WakelockPlusPlatformInterface {
  bool on = false;
  final calls = <bool>[];

  @override
  Future<void> toggle({required bool enable}) async {
    on = enable;
    calls.add(enable);
  }

  @override
  Future<bool> get enabled async => on;
}

/// A file picker that hands back [files].
class FakePicker extends FilePickerPlatform {
  FakePicker(this.files);
  final List<PlatformFile> files;
  FileType? asked;
  int cleared = 0;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    asked = type;
    return files;
  }

  @override
  Future<bool?> clearTemporaryFiles() async {
    cleared++;
    return true;
  }
}

/// A picked file holding [bytes]; with [stuck], the first time it is read
/// it ends short of the last byte, waiting.
final class PickedFile extends PlatformFile {
  PickedFile(this.name, this.bytes, {this.stuck = false});
  @override
  final String name;
  final List<int> bytes;
  bool stuck;
  int reads = 0;
  @override
  Uri get uri => Uri.file('/nowhere/$name');
  @override
  XFile get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => bytes.length;
  @override
  Future<int?> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() => throw UnimplementedError();
  @override
  Stream<Uint8List> readAsByteStream() {
    reads++;
    if (!stuck) return Stream.value(Uint8List.fromList(bytes));
    stuck = false;
    return (StreamController<Uint8List>()..add(Uint8List.fromList(bytes.sublist(0, bytes.length - 1)))).stream;
  }
}

/// The terminal screen against a local SSH server; runs when
/// POCKET_SSH_TEST_PYTHON names a Python that has asyncssh.
void main() {
  final python = Platform.environment['POCKET_SSH_TEST_PYTHON'];
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late Process server;
  late int port;
  final input = <String, StringBuffer>{}; // user -> what the app sent
  final sizes = <String, List<(int, int)>>{}; // user -> window sizes
  final storage = <String, String>{};

  setUpAll(() async {
    if (python == null) return;
    dir = await Directory.systemTemp.createTemp('pocket_ssh_terminal');
    final shell = StringBuffer();
    for (var i = 1; i <= 200; i++) {
      shell.write('line $i of the agent\'s answer\\n');
    }
    shell.write(r'$ ');
    for (final e in {...screens, 'shell': shell.toString()}.entries) {
      await File('${dir.path}/${e.key}.txt').writeAsString(e.value);
    }
    server = await Process.start(python, ['test/fixtures/sftp_server.py', dir.path, '--screens', dir.path]);
    var key = '';
    final ready = Completer<void>();
    server.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      final parts = l.split(' ');
      switch (parts.first) {
        case 'HOSTKEY':
          key = l.substring(8);
        case 'PORT':
          port = int.parse(parts[1]);
          storage['known_hosts_v1'] = '${SSHKnownHosts.hostName('127.0.0.1', port: port)} $key\n';
          if (!ready.isCompleted) ready.complete();
        case 'INPUT':
          final bytes = <int>[
            for (var i = 0; i < parts[2].length; i += 2) int.parse(parts[2].substring(i, i + 2), radix: 16),
          ];
          (input[parts[1]] ??= StringBuffer()).write(utf8.decode(bytes));
        case 'SIZE':
          (sizes[parts[1]] ??= []).add((int.parse(parts[2]), int.parse(parts[3])));
      }
    });
    server.stderr.transform(utf8.decoder).listen(stderr.write);
    await ready.future.timeout(const Duration(seconds: 20));
  });

  tearDownAll(() async {
    if (python == null) return;
    server.kill();
    await dir.delete(recursive: true);
  });

  setUp(() {
    final keep = storage['known_hosts_v1'];
    storage
      ..clear()
      ..['known_hosts_v1'] = keep ?? '';
    input.clear();
    sizes.clear();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'), (
      call,
    ) async {
      final args = (call.arguments as Map?) ?? {};
      final key = args['key'] as String?;
      switch (call.method) {
        case 'read':
          return storage[key];
        case 'write':
          storage[key!] = args['value'] as String;
        case 'delete':
          storage.remove(key);
        case 'readAll':
          return storage;
        case 'containsKey':
          return storage.containsKey(key);
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/wakelock_plus'),
      (call) async => null,
    );
  });

  /// Lets real network I/O run, then rebuilds.
  Future<void> settle(WidgetTester tester, {int rounds = 10}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  String sent(String user) => input[user]?.toString() ?? '';

  /// Calls to the platform's text input: the on-screen keyboard.
  List<String> keyboardCalls(WidgetTester tester) => [
        for (final c in tester.testTextInput.log)
          if (c.method == 'TextInput.show' || c.method == 'TextInput.setClient') c.method,
      ];

  bool terminalFocused() => FocusManager.instance.primaryFocus?.debugLabel == 'terminal';

  /// Opens the terminal on a phone-sized screen and waits for the login;
  /// [themed]: with the app's light and dark themes, as the app has them.
  Future<Host> open(WidgetTester tester, String user, {bool themed = false}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final host = Host(id: 'h-$user', hostname: '127.0.0.1', port: port, username: user, password: 'pw');
    final screen = TerminalScreen(host: host);
    await tester.pumpWidget(
      themed
          ? MaterialApp(theme: appTheme(Brightness.light), darkTheme: appTheme(Brightness.dark), home: screen)
          : MaterialApp(home: screen),
    );
    for (var i = 0; i < 100 && find.text(host.address).evaluate().isEmpty; i++) {
      await settle(tester, rounds: 1);
    }
    expect(find.text(host.address), findsOneWidget, reason: 'logged in');
    await settle(tester);
    return host;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 3);
  }

  /// The terminal's area on screen (the terminal itself may be wider).
  Finder terminal() => find.byType(TouchTerminal);

  double lineHeight() => terminalCellSize(14, TextScaler.noScaling).height;

  /// A swipe the way a finger does it: it rests a moment, then moves.
  Future<void> slowSwipe(WidgetTester tester, Offset from, Offset by) async {
    final g = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 200)); // past the tap's 0.1 s
    for (var i = 1; i <= 10; i++) {
      await g.moveBy(by / 10);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  // ------------------------------------------------------- several sessions

  /// The app's home (host list and sessions) on a phone-sized screen.
  Future<Sessions> home(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final sessions = Sessions();
    await tester.pumpWidget(MaterialApp(home: HomeScreen(sessions: sessions)));
    await settle(tester, rounds: 2);
    return sessions;
  }

  Host hostFor(String user, {bool keepScreenOn = false}) =>
      Host(id: 'h-$user', hostname: '127.0.0.1', port: port, username: user, password: 'pw', keepScreenOn: keepScreenOn);

  /// Opens a session to [user] and waits for the login.
  Future<OpenSession> openSession(WidgetTester tester, Sessions sessions, String user, {bool keepScreenOn = false}) async {
    final s = sessions.open(hostFor(user, keepScreenOn: keepScreenOn));
    for (var i = 0; i < 100 && s.status != SessionStatus.connected; i++) {
      await settle(tester, rounds: 1);
    }
    expect(s.status, SessionStatus.connected, reason: '$user logged in');
    await settle(tester);
    return s;
  }

  /// The terminal of [session], on screen or not.
  Terminal terminalOf(OpenSession session) => (session.key.currentState! as TerminalScreenState).terminal;

  Future<void> closeHome(WidgetTester tester, Sessions sessions) async {
    sessions.closeAll();
    await tester.pumpAndSettle();
    await settle(tester, rounds: 3);
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets('several sessions stay open; each gets only its own typing; Back goes to the list', (tester) async {
    await Store.saveHosts([hostFor('shell')]);
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');

    // Back: to the list, the session still open there.
    await tester.tap(find.byTooltip('Hosts and sessions').hitTestable());
    await tester.pumpAndSettle();
    expect(sessions.current, isNull);
    expect(find.text('Open sessions'), findsOneWidget);
    expect(a.status, SessionStatus.connected);

    // Tapping the host again goes back to its session, not a second one.
    await tester.tap(find.textContaining('· open').hitTestable());
    await tester.pumpAndSettle();
    expect(sessions.length, 1);
    expect(sessions.current, a);
    sessions.showList();
    await tester.pumpAndSettle();

    final b = await openSession(tester, sessions, 'wide');
    expect(sessions.current, b);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await settle(tester);
    expect(sent('wide'), 'x');
    expect(sent('shell'), isNot(contains('x')), reason: 'typing goes to the session on screen only');

    // The switcher (on screen once two are open) goes back to the first,
    // without reopening the keyboard of the one left on the way.
    await tester.tap(find.byTooltip('Show keyboard').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sessions').hitTestable());
    await tester.pumpAndSettle();
    tester.testTextInput.log.clear();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text(a.title)));
    await tester.pumpAndSettle();
    expect(sessions.current, a);
    expect(keyboardCalls(tester), isNot(contains('TextInput.show')), reason: 'no keyboard flicker on switching');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await settle(tester);
    expect(sent('shell'), contains('y'));
    expect(sent('wide'), 'x', reason: 'nothing more for the session in the background');
    expect(b.status, SessionStatus.connected, reason: 'still connected in the background');

    // The bell in the background marks that session, until it is shown.
    terminalOf(b).write('\x07');
    await tester.pump();
    expect(b.attention, isTrue);
    expect(find.byTooltip('Sessions (one is waiting for you)').hitTestable(), findsOneWidget);
    terminalOf(a).write('\x07');
    await tester.pump();
    expect(a.attention, isFalse, reason: 'the session on screen is being looked at');
    b.show();
    await tester.pumpAndSettle();
    expect(b.attention, isFalse);

    // Close session, from the menu.
    await tester.tap(find.byTooltip('More').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close session'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(sessions.all, [a]);
    expect(sessions.current, isNull, reason: 'back to the list');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a session in the background is not resized when the keyboard opens over another', (tester) async {
    // A phone with a system bar at the bottom (a 3-button bar, or an
    // iPhone's home indicator), which the keyboard covers when it opens.
    const bar = FakeViewPadding(bottom: 144);
    tester.view.viewPadding = bar;
    tester.view.padding = bar;
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPadding);
    final sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    await openSession(tester, sessions, 'wide');
    final shell = sizes['shell']!.length;
    final wide = sizes['wide']!.last;

    // As the system reports it: the bar's padding goes under the keyboard.
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await settle(tester);
    expect(sizes['wide']!.last.$2, lessThan(wide.$2), reason: 'the session on screen makes room for the keyboard');
    expect(sizes['shell']!.length, shell, reason: 'the one in the background keeps its size');

    tester.view.resetViewInsets();
    tester.view.padding = bar;
    await tester.pumpAndSettle();
    await settle(tester);
    expect(sizes['wide']!.last, wide, reason: 'back to its size when the keyboard closes');
    expect(sizes['shell']!.length, shell, reason: 'and the one in the background was never resized');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Back from a session goes to the list; from the list, it asks before closing them', (tester) async {
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    await tester.binding.handlePopRoute(); // the system's Back
    await tester.pumpAndSettle();
    expect(sessions.current, isNull);
    expect(sessions.all, [a]);
    expect(a.status, SessionStatus.connected);
    expect(find.text('Close the open sessions?'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Close the open sessions?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(sessions.length, 1);
    await closeHome(tester, sessions);
  }, skip: python == null);

  TerminalScreenState stateOf(OpenSession s) => s.key.currentState! as TerminalScreenState;

  testWidgets('an edit in the host list reaches its open session; Keep screen on keeps the edit', (tester) async {
    await Store.saveHosts([hostFor('shell')]);
    final sessions = await home(tester);
    await tester.tap(find.text('shell@127.0.0.1').hitTestable()); // from the list
    for (var i = 0; i < 100 && (sessions.isEmpty || sessions.all.single.status != SessionStatus.connected); i++) {
      await settle(tester, rounds: 1);
    }
    final a = sessions.all.single;
    expect(a.status, SessionStatus.connected);
    await settle(tester);

    sessions.showList();
    await tester.pumpAndSettle();
    await tester.longPress(find.textContaining('· open').hitTestable());
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Startup command (optional)'), 'echo back-in-zellij');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await settle(tester, rounds: 3);
    expect(a.host.startupCommand, 'echo back-in-zellij');
    expect(stateOf(a).widget.host.startupCommand, 'echo back-in-zellij');

    // Keep screen on, toggled in the session, must not undo the edit.
    a.show();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Keep screen on').hitTestable());
    await tester.pumpAndSettle();
    await settle(tester, rounds: 3);
    final saved = (await tester.runAsync(Store.loadHosts))!.single;
    expect(saved.startupCommand, 'echo back-in-zellij');
    expect(saved.keepScreenOn, isTrue);

    // The next connection runs the new startup command.
    stateOf(a).disconnect();
    await tester.pump();
    input.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // reconnect
    for (var i = 0; i < 100 && a.status != SessionStatus.connected; i++) {
      await settle(tester, rounds: 1);
    }
    await settle(tester);
    expect(sent('shell'), contains('echo back-in-zellij\r'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a session in the background that needs a password waits until it is opened', (tester) async {
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    final b = sessions.open(Host(id: 'h-wide', hostname: '127.0.0.1', port: port, username: 'wide'));
    a.show(); // b connects in the background
    for (var i = 0; i < 100 && !b.attention; i++) {
      await settle(tester, rounds: 1);
    }
    expect(b.attention, isTrue, reason: 'marked as waiting for you');
    expect(find.text('Password'), findsNothing, reason: 'not asked over the session on screen');
    expect(sessions.current, a);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await settle(tester);
    expect(sent('shell'), contains('q'), reason: 'typing still goes to the session on screen');

    b.show();
    await tester.pumpAndSettle();
    expect(find.text('Password'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'pw');
    await tester.tap(find.text('OK'));
    for (var i = 0; i < 100 && b.status != SessionStatus.connected; i++) {
      await settle(tester, rounds: 1);
    }
    expect(b.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  /// Another test server, started with [args]; its host key is trusted if
  /// [trust]. The passwords and codes it gets go to [given]. Its port.
  Future<int> extraServer(WidgetTester tester, List<String> args, {bool trust = false, List<String>? given}) async {
    final r = (await tester.runAsync(() async {
      final p = await Process.start(python!, ['test/fixtures/sftp_server.py', dir.path, '--screens', dir.path, ...args]);
      final port = Completer<int>();
      var key = '';
      p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
        if (l.startsWith('HOSTKEY ')) key = l.substring(8);
        if (l.startsWith('GIVEN ')) given?.add(l.substring(6));
        if (l.startsWith('PORT ') && !port.isCompleted) port.complete(int.parse(l.split(' ')[1]));
      });
      return (p, await port.future.timeout(const Duration(seconds: 20)), () => key);
    }))!;
    addTearDown(() => r.$1.kill());
    if (trust) {
      storage['known_hosts_v1'] = '${storage['known_hosts_v1']}${SSHKnownHosts.hostName('127.0.0.1', port: r.$2)} ${r.$3()}\n';
    }
    return r.$2;
  }

  /// A second server, which gives up on a login after 2 s, as OpenSSH does
  /// after its LoginGraceTime (2 minutes by default). Its host key is new,
  /// so a session to it waits on the New server question. Its port.
  Future<int> strictServer(WidgetTester tester) => extraServer(tester, ['--login-timeout', '2']);

  Finder dialogField() => find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));

  /// What [s]'s terminal shows, a line wrapped at the edge joined back up.
  String screenText(OpenSession s) {
    final b = terminalOf(s).buffer;
    final out = StringBuffer();
    for (var i = 0; i < b.lines.length; i++) {
      final line = b.lines[i].toString();
      if (i > 0 && !b.lines[i].isWrapped) out.write('\n');
      // A line that goes on in the next keeps its spaces up to the edge.
      final goesOn = i + 1 < b.lines.length && b.lines[i + 1].isWrapped;
      out.write(goesOn ? line : line.trimRight());
    }
    return out.toString();
  }

  /// The screen as running text: the app breaks its messages between words.
  String said(OpenSession s) => screenText(s).replaceAll(RegExp(r'\s+'), ' ');

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 150 && !done(); i++) {
      await settle(tester, rounds: 1);
    }
  }

  /// Answers the question titled [title] with [text]; what it said.
  Future<String> answer(WidgetTester tester, String title, String? text) async {
    await until(tester, () => find.text(title).evaluate().isNotEmpty);
    final asked = tester
        .widgetList<Text>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Text)))
        .map((t) => t.data ?? '')
        .join('|');
    if (text != null) await tester.enterText(dialogField(), text);
    await tester.tap(find.text(text == null ? 'Cancel' : 'OK'));
    await tester.pumpAndSettle();
    return asked;
  }

  testWidgets('switching from the sheet while writing in the compose bar does not flash the keyboard', (tester) async {
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    final b = await openSession(tester, sessions, 'wide');
    await tester.tap(find.byTooltip('Compose bar').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide keyboard').hitTestable(), findsOneWidget, reason: 'writing in the compose bar');

    await tester.tap(find.byTooltip('Sessions').hitTestable());
    await tester.pumpAndSettle();
    tester.testTextInput.log.clear();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text(a.title)));
    await tester.pumpAndSettle();
    expect(sessions.current, a);
    expect(keyboardCalls(tester), isNot(contains('TextInput.show')), reason: 'no keyboard flash on switching');

    // Back in the first one, its compose bar can be written in again.
    b.show();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide keyboard').hitTestable(), findsOneWidget, reason: 'the compose bar takes the keyboard again');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a question that waited longer than its connection is not asked', (tester) async {
    final strict = await strictServer(tester);
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    final b = sessions.open(Host(id: 'h-strict', hostname: '127.0.0.1', port: strict, username: 'wide', password: 'pw'));
    a.show();
    await until(tester, () => b.attention);
    expect(b.attention, isTrue, reason: 'its host key question waits');
    await until(tester, () => b.status == SessionStatus.closed);
    expect(b.status, SessionStatus.closed);
    expect(b.attention, isFalse, reason: 'nothing waits for you any more');
    b.show();
    await tester.pumpAndSettle();
    expect(find.text('New server'), findsNothing, reason: 'not asked for a connection that is gone');
    expect(storage['known_hosts_v1'], isNot(contains(SSHKnownHosts.hostName('127.0.0.1', port: strict))));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Files asked for from the list open when the session is shown, not over the list', (tester) async {
    final sessions = await home(tester);
    final a = sessions.open(hostFor('shell'), openFiles: true);
    sessions.showList(); // before the login lands
    await tester.pump();
    await until(tester, () => a.status == SessionStatus.connected);
    await settle(tester);
    expect(find.text('Open sessions'), findsOneWidget);
    expect(find.text('Open sessions').hitTestable(), findsOneWidget, reason: 'nothing pushed over the list');
    a.show();
    await tester.pump(); // shown; the Files page is pushed after this frame
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // the page's way in; not long enough for
    // the Files screen's own timeouts, which run on the test's clock against a real server
    expect(find.byType(SftpScreen), findsOneWidget, reason: 'the files open once the session is shown');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a host key is saved for the server it came from, even if the host was edited meanwhile', (tester) async {
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    storage['known_hosts_v1'] = ''; // the next one meets a new server
    final b = sessions.open(hostFor('wide'));
    a.show();
    await until(tester, () => b.attention);
    expect(b.attention, isTrue, reason: 'its host key question waits');
    // Meanwhile the host is edited to another port.
    b.updateHost(b.host.copy(id: b.host.id)..port = 1);
    b.show();
    await tester.pumpAndSettle();
    expect(find.text('New server'), findsOneWidget);
    await tester.tap(find.text('Trust'));
    await until(tester, () => b.status == SessionStatus.connected);
    expect(b.status, SessionStatus.connected);
    final known = storage['known_hosts_v1']!;
    expect(known, contains(SSHKnownHosts.hostName('127.0.0.1', port: port)));
    expect(known, isNot(contains(SSHKnownHosts.hostName('127.0.0.1', port: 1))));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('tapping a disconnected session, or its host, connects it again', (tester) async {
    await Store.saveHosts([hostFor('shell')]);
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    stateOf(a).disconnect();
    await tester.pump();
    expect(a.status, SessionStatus.closed);
    sessions.showList();
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('· open').hitTestable());
    await until(tester, () => a.status == SessionStatus.connected);
    expect(sessions.current, a);
    expect(a.status, SessionStatus.connected);

    // And so does tapping the session itself, under Open sessions.
    stateOf(a).disconnect();
    await tester.pump();
    sessions.showList();
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(SessionTile), matching: find.text(a.title)).hitTestable());
    await until(tester, () => a.status == SessionStatus.connected);
    expect(a.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Files opened from the list give the focus back to the terminal when closed', (tester) async {
    await Store.saveHosts([hostFor('shell')]);
    final sessions = await home(tester);
    await tester.tap(find.text('shell@127.0.0.1').hitTestable());
    await until(tester, () => !sessions.isEmpty && sessions.all.single.status == SessionStatus.connected);
    final a = sessions.all.single;
    await settle(tester);
    await tester.tap(find.byTooltip('Hosts and sessions').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More').hitTestable()); // the host's menu
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files (SFTP)'));
    await tester.pump();
    await until(tester, () => find.text('Upload').evaluate().isNotEmpty);
    expect(find.byType(SftpScreen), findsOneWidget);

    // Closing Files: the list's Add host button must not fly over the
    // terminal on the way (it stays laid out under the sessions).
    await tester.pump(const Duration(seconds: 1)); // Files' own button is in
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Add host'), findsNothing, reason: 'no button flying over the terminal');
    await tester.pumpAndSettle();
    await settle(tester, rounds: 3);
    expect(sessions.current, a);
    input.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await settle(tester);
    expect(sent('shell'), 'w', reason: 'a hardware keyboard types into the terminal again');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Files from the menu give the focus back to the compose bar being written in', (tester) async {
    final sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    await tester.tap(find.byTooltip('Compose bar').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide keyboard').hitTestable(), findsOneWidget, reason: 'writing in the compose bar');
    await tester.tap(find.byTooltip('More').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files (SFTP)'));
    await tester.pump();
    await until(tester, () => find.text('Upload').evaluate().isNotEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(terminalFocused(), isFalse);
    expect(find.byTooltip('Hide keyboard').hitTestable(), findsOneWidget, reason: 'back in the compose bar, keyboard up');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets("a session's messages stay with it", (tester) async {
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    await tester.tap(find.byTooltip('More').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Keep screen on').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('The screen stays on').hitTestable(), findsOneWidget);
    sessions.showList();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('The screen stays on').hitTestable(), findsNothing, reason: 'not on the host list');
    a.show();
    await tester.pumpAndSettle();
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Files asked for a login that failed do not open after a later one', (tester) async {
    final sessions = await home(tester);
    final good = hostFor('shell');
    final a = sessions.open(good.copy(id: good.id)..port = 1, openFiles: true); // refused
    await until(tester, () => a.status == SessionStatus.closed);
    expect(a.status, SessionStatus.closed);
    a.updateHost(good);
    await tester.pump();
    stateOf(a).reconnect();
    await until(tester, () => a.status == SessionStatus.connected);
    expect(a.status, SessionStatus.connected);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SftpScreen), findsNothing, reason: 'not popping up over the terminal later');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a waiting mark from the bell stays when a question is dropped', (tester) async {
    final strict = await strictServer(tester);
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    final b = sessions.open(Host(id: 'h-strict', hostname: '127.0.0.1', port: strict, username: 'wide', password: 'pw'));
    a.show();
    await tester.pump();
    terminalOf(b).write('\x07'); // the program rang the bell
    expect(b.attention, isTrue);
    await until(tester, () => b.status == SessionStatus.closed); // its question was dropped
    expect(b.status, SessionStatus.closed);
    expect(b.attention, isTrue, reason: 'the bell still says the program wants you');
    await closeHome(tester, sessions);
  }, skip: python == null);

  /// A TCP proxy in front of the test server: [mode] 'ok', 'reset' (accept
  /// then close: dies in the SSH handshake), 'hole' (accept, never answer),
  /// 'freeze' (as 'hole', and open connections stop carrying anything but
  /// stay open: a phone that changed network), 'upfreeze' (what the app
  /// sends no longer gets through; what the server sends still does),
  /// 'stall' (what the app sends is dropped, and what the server sends is
  /// held), 'downhold' (what the app sends gets through; what the server
  /// sends is held), 'down' (no listener: connection refused). What is
  /// held comes in once the mode is neither 'stall' nor 'downhold'.
  /// [count] is how many connections were made, [closed] how many of them the
  /// app has closed.
  Future<({int port, void Function() drop, Future<void> Function(String) mode, int Function() count, int Function() closed})> proxy(WidgetTester tester, {int? to}) async {
    final r = (await tester.runAsync(() async {
      ServerSocket? server = await ServerSocket.bind('127.0.0.1', 0);
      final port0 = server.port;
      final open = <Socket>[];
      final held = <(Socket, List<int>)>[]; // 'stall'
      final drips = <Socket>[]; // 'drip'
      var m = 'ok';
      var made = 0, ended = 0;
      void serve(ServerSocket srv) => srv.listen((c) async {
            made++;
            if (m == 'reset') {
              c.destroy();
              return;
            }
            // A connection reset by the other side: SO_LINGER with no time.
            void rst() {
              c.setRawOption(RawSocketOption(1, 13, Uint8List.fromList([1, 0, 0, 0, 0, 0, 0, 0])));
              c.destroy();
            }

            if (m == 'rst') return rst();
            // A proxy for a network that breaks: errors on its own
            // sockets (a reset peer) are what it is for.
            c.done.ignore();
            if (m == 'hangup') {
              await c.close();
              return;
            }
            Stream<List<int>> from = c;
            if (m == 'drip') {
              // A line now and then, and never the greeting.
              open.add(c);
              c.listen((_) {}, onError: (_) {});
              drips.add(c);
              return;
            }
            if (const {'web', 'echo', 'shy', 'busy', 'rstlate'}.contains(m)) {
              // Both say nothing until the client has.
              final spoke = Completer<void>();
              final all = StreamController<List<int>>();
              c.listen((d) {
                all.add(d);
                if (!spoke.isCompleted) spoke.complete();
              }, onDone: all.close, onError: (_) => all.close());
              await spoke.future;
              if (m == 'rstlate') return rst();
              if (m == 'busy') {
                c.write('Exceeded MaxStartups\r\n');
                await c.close();
                return;
              }
              if (m == 'echo') {
                c.write("HTTP/1.0 400 Bad request syntax ('SSH-2.0-PocketSSH')\r\n");
                await c.close();
                return;
              }
              if (m == 'web') {
                c.write('HTTP/1.1 400 Bad Request\r\n\r\n');
                await c.close();
                return;
              }
              from = all.stream;
            }
            if (m == 'hole' || m == 'freeze') {
              open.add(c);
              c.listen((_) {}, onError: (_) {});
              return;
            }
            try {
              final up = await Socket.connect('127.0.0.1', to ?? port);
              up.done.ignore();
              open..add(c)..add(up);
              // 'freeze': nothing gets through any more, and nothing closes.
              from.listen((d) => m == 'freeze' || m == 'upfreeze' || m == 'stall' ? null : up.add(d),
                  onDone: () {
                ended++;
                up.destroy();
              }, onError: (_) => up.destroy());
              up.listen((d) {
                if (m == 'freeze') return;
                if (m == 'stall' || m == 'downhold') {
                  held.add((c, d));
                } else {
                  c.add(d);
                }
              }, onDone: () => c.destroy(), onError: (_) => c.destroy());
            } catch (_) {
              c.destroy();
            }
          }, onError: (_) {});
      serve(server);
      return (
        port: port0,
        count: () => made,
        closed: () => ended,
        drop: () {
          for (final s in open) {
            s.destroy();
          }
          open.clear();
        },
        mode: (String v) async {
          if (v == 'line') {
            for (final c in drips) {
              c.write('wait\r\n');
            }
            return;
          }
          m = v;
          if (v != 'stall' && v != 'downhold') {
            for (final (c, d) in held) {
              try {
                c.add(d);
              } catch (_) {}
            }
            held.clear();
          }
          if (v == 'down') {
            await server?.close();
            server = null;
          } else if (server == null) {
            server = await ServerSocket.bind('127.0.0.1', port0);
            serve(server!);
          }
        },
      );
    }))!;
    addTearDown(() => tester.runAsync(() => r.mode('down')));
    final line = storage['known_hosts_v1']!.trim().split('\n').firstWhere((l) => l.startsWith(SSHKnownHosts.hostName('127.0.0.1', port: to ?? port)));
    final key = line.substring(line.indexOf(' ') + 1);
    storage['known_hosts_v1'] = '${storage['known_hosts_v1']}${SSHKnownHosts.hostName('127.0.0.1', port: r.port)} $key\n';
    return r;
  }

  /// The app going off screen, and coming back, through the states a
  /// phone goes through (on the way back, on screen before in focus).
  Future<void> goAway(WidgetTester tester) async {
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
  }

  Future<void> comeBack(WidgetTester tester) async {
    for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
  }

  /// Waits for [done] while the app's timers run: a second of the test's
  /// clock, and some real time for the server, per step.
  Future<void> overTime(WidgetTester tester, bool Function() done, {int seconds = 60}) async {
    for (var i = 0; i < seconds && !done(); i++) {
      await tester.pump(const Duration(seconds: 1));
      await settle(tester, rounds: 1);
    }
  }

  /// Waits for a login. The app has only [seconds] of the test's clock to
  /// start it, but the login itself is real, and may take a busy machine longer
  /// than the moments these last: that is waited for with the clock stopped.
  Future<void> connected(WidgetTester tester, OpenSession s, {int seconds = 60}) async {
    await overTime(tester, () => s.status == SessionStatus.connected, seconds: seconds);
    for (var i = 0; i < 300 && s.status == SessionStatus.connecting; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
  }

  Future<OpenSession> throughProxy(WidgetTester tester, Sessions sessions, int port) async {
    final s = sessions.open(Host(id: 'h-px', hostname: '127.0.0.1', port: port, username: 'shell', password: 'pw'));
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    await settle(tester);
    return s;
  }

  testWidgets('a reconnect cut off in the middle of the login keeps retrying', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // The network drops; the next attempts get through to the server but
    // are cut during the handshake (a handover, a server booting).
    await tester.runAsync(() => p.mode('reset'));
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.connecting, seconds: 10);
    await overTime(tester, () => s.status != SessionStatus.connecting, seconds: 10);
    expect(s.status, SessionStatus.reconnecting, reason: 'still retrying after a cut handshake');
    await tester.runAsync(() => p.mode('ok'));
    await connected(tester, s);
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a login that never answers is given up and retried; Enter starts again sooner', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.runAsync(() => p.mode('hole')); // the server never answers
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.connecting, seconds: 10);
    expect(s.status, SessionStatus.connecting);
    // After a while, Enter (or ⟳, or tapping the session) starts again.
    await tester.pump(const Duration(seconds: 11));
    await settle(tester, rounds: 1);
    expect(find.byTooltip('Reconnect'), findsOneWidget, reason: 'a way to start again');
    await tester.runAsync(() => p.mode('ok'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await connected(tester, s, seconds: 10);
    expect(s.status, SessionStatus.connected, reason: 'Enter gave up the stuck attempt');

    // Left alone, a login that never answers is given up after 30 s, and
    // retried.
    await tester.runAsync(() => p.mode('hole'));
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.connecting, seconds: 10);
    await overTime(tester, () => s.status != SessionStatus.connecting, seconds: 40);
    expect(s.status, SessionStatus.reconnecting, reason: 'given up after the login timeout, and retrying');
    expect(said(s), contains('said nothing in 30 s. It may be overloaded, or the network was cut off.'));
    await tester.runAsync(() => p.mode('ok'));
    await connected(tester, s);
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a connection that stops answering is noticed and reconnected', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // Nothing gets through any more, but nothing closes the connection
    // either (a phone that changed network): it must not sit there looking
    // connected.
    await tester.runAsync(() => p.mode('freeze'));
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 50);
    expect(s.status, isNot(SessionStatus.connected), reason: 'the dead connection was noticed');
    expect(said(s), contains('The server stopped answering.'));
    await tester.runAsync(() => p.mode('ok'));
    await connected(tester, s, seconds: 90);
    expect(s.status, SessionStatus.connected, reason: 'and reconnected');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a connection still delivering output is not taken for dead', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'chatty', password: 'pw'));
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    // The checks' replies are stuck (here: nothing the app sends gets
    // through), but output keeps arriving, as over a weak link busy with
    // a build's output: slow, not dead.
    await tester.runAsync(() => p.mode('upfreeze'));
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 60);
    expect(s.status, SessionStatus.connected, reason: 'still delivering, so still connected');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('connections the network keeps dropping soon after the login keep being retried', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    String lastDelay() => RegExp(r'Reconnecting in (\d+) s').allMatches(screenText(s)).last.group(1)!;
    // Walking between Wi-Fi and mobile data: each connection lasts a few
    // seconds. More drops than there are retries, and each login starts
    // them over, as the network is back.
    for (var i = 0; i < 8; i++) {
      p.drop();
      await overTime(tester, () => s.status != SessionStatus.connected, seconds: 5);
      await settle(tester);
      expect(lastDelay(), '2', reason: 'drop ${i + 1} retried as soon as the first');
      // The 2 s wait passes in fake time; the login itself takes real time,
      // which a busy machine can stretch past a few fake seconds.
      await overTime(tester, () => s.status != SessionStatus.reconnecting, seconds: 5);
      await until(tester, () => s.status == SessionStatus.connected);
      expect(s.status, SessionStatus.connected, reason: 'drop ${i + 1}');
    }
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a password being typed does not go on into the compose bar when its connection dies', (tester) async {
    final slow = await extraServer(tester, ['--login-timeout', '2'], trust: true);
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.tap(find.byTooltip('Compose bar').hitTestable());
    await tester.pumpAndSettle();
    final compose = find.widgetWithText(TextField, 'Write a message…');
    FocusNode composeNode() => tester.widget<TextField>(compose).focusNode!;
    expect(composeNode().hasFocus, isTrue, reason: 'writing in the compose bar');
    // Reconnecting to a server that asks for the password, and gives up on
    // the login while it is being typed.
    s.updateHost(Host(id: 'h-px', hostname: '127.0.0.1', port: slow, username: 'shell'));
    await tester.pump();
    p.drop();
    await until(tester, () => find.text('Password').evaluate().isNotEmpty);
    expect(find.text('Password'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.enterText(dialogField(), 'hunt');
    await until(tester, () => s.status == SessionStatus.closed);
    await tester.pumpAndSettle();
    expect(find.text('Password'), findsNothing);
    expect(composeNode().hasFocus, isFalse, reason: 'the rest of the password would land in the compose bar');
    expect(terminalFocused(), isFalse, reason: 'or in the terminal');
    expect(tester.testTextInput.isVisible, isFalse, reason: 'the keyboard is closed');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a check left unanswered is no verdict when other data came meanwhile', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'chatty', password: 'pw'));
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    // A weak link: what the server sends is held up for a while (and the
    // check sent once it has been quiet never gets an answer), then comes
    // in while the check is still waiting.
    await tester.runAsync(() => p.mode('stall'));
    await overTime(tester, () => false, seconds: 21); // quiet: a check went out
    await tester.runAsync(() => p.mode('upfreeze')); // the output comes in
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 30);
    expect(s.status, SessionStatus.connected, reason: 'slow, not dead');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a message sent just before the connection died is put back in the compose bar', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.tap(find.byTooltip('Compose bar').hitTestable());
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'Write a message…');
    // Sent, and the server is heard from afterwards: it got there.
    await tester.enterText(field, 'first message');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(milliseconds: 200));
    await overTime(tester, () => false, seconds: 25);
    p.drop();
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 5);
    expect(find.text('first message'), findsNothing, reason: 'answered by the server: not put back');
    await connected(tester, s, seconds: 10);
    expect(s.status, SessionStatus.connected);
    // Sent into a connection that had died without a word.
    await tester.runAsync(() => p.mode('freeze'));
    await settle(tester); // what was already on its way arrives
    await tester.enterText(field, 'a long message for the agent');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('a long message for the agent'), findsNothing, reason: 'sent');
    // Nothing seems to happen: sent again, shorter.
    await tester.pump(const Duration(seconds: 3));
    await tester.enterText(field, 'hello?');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(field, 'the next one'); // a draft, meanwhile
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 50);
    expect(s.status, isNot(SessionStatus.connected));
    await tester.pump();
    expect(find.text('a long message for the agent\n\nhello?\n\nthe next one'), findsOneWidget,
        reason: 'both back in the compose bar, before the draft');
    expect(find.textContaining('back in the compose bar'), findsOneWidget);
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  /// Opens the compose bar; its field.
  Future<Finder> composeOpen(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Compose bar').hitTestable());
    await tester.pumpAndSettle();
    return find.widgetWithText(TextField, 'Write a message…');
  }

  /// Sends [text] from the compose bar ([enter]: with Enter, else as a
  /// long press does, without) and lets it go out.
  Future<void> send(WidgetTester tester, Finder field, String text, {bool enter = true}) async {
    await tester.enterText(field, text);
    if (enter) {
      await tester.tap(find.byIcon(Icons.send));
    } else {
      await tester.longPress(find.byIcon(Icons.send));
    }
    await tester.pump(const Duration(milliseconds: 200));
    await settle(tester, rounds: 3);
  }

  /// Waits for the heartbeat to take the frozen connection for dead.
  Future<void> dies(WidgetTester tester, OpenSession s) async {
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 50);
    expect(s.status, isNot(SessionStatus.connected));
    await tester.pump();
  }

  testWidgets('a confirmation for an earlier message does not cover one sent after it', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    final field = await composeOpen(tester);
    // A slow link: the server gets the first message, but its answer is
    // held up while the second goes out.
    await tester.runAsync(() => p.mode('downhold'));
    await settle(tester);
    await send(tester, field, 'message A');
    await tester.enterText(field, 'message B');
    await tester.tap(find.byIcon(Icons.send));
    // The answer for A comes in while B is on its way (before its Enter),
    // and then the link dies.
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(() => p.mode('ok'));
    await settle(tester, rounds: 2);
    await tester.runAsync(() => p.mode('freeze'));
    await tester.pump(const Duration(milliseconds: 200));
    await dies(tester, s);
    expect(tester.widget<TextField>(field).controller!.text, 'message B', reason: 'B was not confirmed; A was');
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a message the server confirmed is not put back with a later one', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    final field = await composeOpen(tester);
    // The first message gets there, its answer held up; the second never
    // does. Then the answer for the first comes in, and the link dies.
    await tester.runAsync(() => p.mode('downhold'));
    await settle(tester);
    await send(tester, field, 'message A');
    await tester.runAsync(() => p.mode('stall'));
    await send(tester, field, 'message B');
    await tester.runAsync(() => p.mode('ok'));
    await settle(tester, rounds: 3);
    await tester.runAsync(() => p.mode('freeze'));
    await dies(tester, s);
    expect(tester.widget<TextField>(field).controller!.text, 'message B', reason: 'A arrived: sending it again would repeat it');
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('text inserted without Enter is put back with a word about the input line', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    final field = await composeOpen(tester);
    await tester.runAsync(() => p.mode('freeze'));
    await settle(tester);
    await send(tester, field, 'half a command', enter: false);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty, reason: 'inserted');
    await dies(tester, s);
    expect(tester.widget<TextField>(field).controller!.text, 'half a command');
    expect(find.textContaining("may also still be on the program's input line"), findsOneWidget);
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Disconnect puts back a message the server had not confirmed', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.tap(find.byTooltip('Compose bar').hitTestable());
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'Write a message…');
    await tester.runAsync(() => p.mode('freeze'));
    await settle(tester);
    await tester.enterText(field, 'into the void');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('into the void'), findsNothing, reason: 'sent');
    // Looks stuck: disconnected by hand, before the app noticed.
    stateOf(s).disconnect();
    await tester.pump();
    expect(s.status, SessionStatus.closed);
    expect(find.text('into the void'), findsOneWidget, reason: 'back in the compose bar');
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets("another session's file transfer does not stop a dead connection being noticed", (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    final b = await throughProxy(tester, sessions, p.port);
    stateOf(a).debugTransfer(running: true);
    await tester.runAsync(() => p.mode('freeze'));
    await overTime(tester, () => b.status != SessionStatus.connected, seconds: 50);
    expect(b.status, isNot(SessionStatus.connected), reason: "a's transfer is no reason to leave b frozen");
    stateOf(a).debugTransfer(running: false);
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a dead connection is noticed in split screen too', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // On screen, with another app focused.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.runAsync(() => p.mode('freeze'));
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 50);
    expect(s.status, isNot(SessionStatus.connected), reason: 'noticed while on screen');
    await tester.runAsync(() => p.mode('ok'));
    await connected(tester, s, seconds: 20);
    expect(s.status, SessionStatus.connected, reason: 'and reconnected without a touch');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('back in focus, the connection is checked at once', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // Control Center (or the notification shade) over the app, and Wi-Fi
    // turned off there.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.runAsync(() => p.mode('freeze'));
    await settle(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 8);
    expect(s.status, isNot(SessionStatus.connected), reason: 'checked on coming back, not left to the heartbeat');
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('in split screen, focusing the app reconnects after the retries ran out', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    // A long outage while the other app has the focus.
    await tester.runAsync(() => p.mode('down'));
    p.drop();
    await overTime(tester, () => said(s).contains('Press Enter or tap ⟳ to reconnect.'), seconds: 200);
    expect(s.status, SessionStatus.closed, reason: 'the retries ran out');
    expect(screenText(s), contains('Reconnecting in 30 s'), reason: 'they ran while another app had the focus');
    await tester.runAsync(() => p.mode('ok'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await connected(tester, s, seconds: 10);
    expect(s.status, SessionStatus.connected, reason: 'focusing the app starts again');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('an attempt stuck while the app was away is started afresh on coming back', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.runAsync(() => p.mode('hole')); // the server never answers
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.connecting, seconds: 10);
    expect(s.status, SessionStatus.connecting);
    // Away while that attempt hangs.
    await goAway(tester);
    await tester.pump(const Duration(seconds: 11));
    await tester.runAsync(() => p.mode('ok'));
    await comeBack(tester);
    // Nothing from the server for 5 s more: a new attempt.
    await tester.pump(const Duration(seconds: 6));
    await until(tester, () => s.status == SessionStatus.connected); // under 5 s of the app's time
    expect(s.status, SessionStatus.connected, reason: 'not left to the 30 s login timeout');
    await closeHome(tester, sessions);
  }, skip: python == null);

  int attempts(OpenSession s) => 'Connecting to'.allMatches(screenText(s)).length;

  testWidgets('a slow login is not started again on getting the focus back', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.runAsync(() => p.mode('hole')); // a login that takes its time
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.connecting, seconds: 10);
    await tester.pump(const Duration(seconds: 11));
    await settle(tester);
    final before = attempts(s);
    // The notification shade pulled down and closed meanwhile.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(s.status, SessionStatus.connecting);
    expect(attempts(s), before, reason: 'the attempt goes on');
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('back on screen, a login still hearing from the server is not started again', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // A weak signal: the server's answers are held up.
    await tester.runAsync(() => p.mode('downhold'));
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.connecting, seconds: 10);
    await goAway(tester);
    await tester.pump(const Duration(seconds: 11));
    final before = attempts(s);
    await comeBack(tester);
    // Some of them come in just after: the login is moving, slowly.
    await tester.runAsync(() async {
      await p.mode('ok');
      await p.mode('stall');
    });
    await settle(tester);
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(s.status, SessionStatus.connecting);
    expect(attempts(s), before, reason: 'the server was heard from: not started again');
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('back on screen, a login opening its shell is not started again', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // A server slow to open the shell after the login (a slow
    // systemd-logind), saying nothing meanwhile.
    final hold = Completer<void>();
    var loggedIn = false;
    TerminalScreenState.debugBeforeShell = () {
      loggedIn = true;
      return hold.future;
    };
    addTearDown(() => TerminalScreenState.debugBeforeShell = null);
    p.drop();
    await overTime(tester, () => loggedIn, seconds: 10);
    expect(loggedIn, isTrue);
    expect(s.status, SessionStatus.connecting);
    await goAway(tester);
    await tester.pump(const Duration(seconds: 11));
    final before = attempts(s);
    await comeBack(tester);
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(s.status, SessionStatus.connecting);
    expect(attempts(s), before, reason: 'logged in: the shell is on its way');
    hold.complete();
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('back on screen, a login whose shell stays silent too long is started again', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // The network died while the server was opening the shell.
    final hold = Completer<void>();
    var loggedIn = false;
    TerminalScreenState.debugBeforeShell = () {
      if (loggedIn) return Future.value();
      loggedIn = true;
      return hold.future;
    };
    addTearDown(() => TerminalScreenState.debugBeforeShell = null);
    p.drop();
    await overTime(tester, () => loggedIn, seconds: 10);
    expect(loggedIn, isTrue);
    await goAway(tester);
    await tester.pump(const Duration(seconds: 11));
    final before = attempts(s);
    await comeBack(tester);
    // PAM gives systemd-logind 25 s: a shell may still come until then.
    await tester.pump(const Duration(seconds: 28));
    expect(attempts(s), before, reason: 'the shell may still come');
    await tester.pump(const Duration(seconds: 3));
    expect(attempts(s), before + 1, reason: 'started again before the 60 s run out');
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    hold.complete();
    await settle(tester);
    expect(s.status, SessionStatus.connected, reason: 'the attempt given up changes nothing');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a connection cut off in the middle of a sequence says so on a line of its own', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // zellij's message for an outer zellij, and a window title.
    for (final cut in ['\x1bP26661nChUK', '\x1b]0;tit']) {
      terminalOf(s).write('\r\ncut here$cut');
      p.drop();
      await overTime(tester, () => s.status != SessionStatus.connected, seconds: 5);
      expect(screenText(s), matches(RegExp(r'cut here\nConnection \w+', multiLine: true)));
      await overTime(tester, () => s.status != SessionStatus.reconnecting, seconds: 5);
      await until(tester, () => s.status == SessionStatus.connected);
      expect(s.status, SessionStatus.connected);
    }
    // Disconnect in the menu, too.
    terminalOf(s).write('\r\ncut here\x1bP26661nChUK');
    await tester.tap(find.byType(PopupMenuButton<String>).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(screenText(s), contains('cut here\nDisconnected.'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a character cut off with the connection does not show after the message', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'cut', password: 'pw'));
    await until(tester, () => s.status == SessionStatus.connected);
    await until(tester, () => screenText(s).contains('cut here'));
    expect(screenText(s), contains('cut here'));
    p.drop();
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 5);
    await settle(tester);
    expect(screenText(s), matches(RegExp(r'cut here\nConnection \w+')));
    expect(screenText(s), isNot(contains('\uFFFD')));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('leaving again at once, a hung attempt is not started again off screen', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.runAsync(() => p.mode('hole'));
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.connecting, seconds: 10);
    await goAway(tester);
    await tester.pump(const Duration(seconds: 11));
    final before = attempts(s);
    await comeBack(tester);
    await tester.pump(const Duration(seconds: 1));
    await goAway(tester); // a glance, and gone again
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(attempts(s), before, reason: 'nothing started while off screen');
    await comeBack(tester);
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(attempts(s), before + 1, reason: 'back on screen, the hung attempt is replaced');
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets("back in focus during the heartbeat's own check, the connection is still checked at once", (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.runAsync(() => p.mode('freeze'));
    await settle(tester);
    // The heartbeat has just asked the server (and gives it 15 s).
    await overTime(tester, () => stateOf(s).debugHeartbeatChecking, seconds: 30);
    expect(stateOf(s).debugHeartbeatChecking, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 8);
    expect(s.status, isNot(SessionStatus.connected), reason: 'checked on coming back, in 5 s');
    await tester.runAsync(() => p.mode('ok'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Send tapped again while a message goes out keeps the second in the compose bar', (tester) async {
    final sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    input.clear();
    final field = await composeOpen(tester);
    await tester.enterText(field, 'first');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(milliseconds: 20)); // its Enter not sent yet
    await tester.enterText(field, 'second');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
    expect(tester.widget<TextField>(field).controller!.text, 'second', reason: 'not joined to the first on one line');
    expect(sent('shell'), isNot(contains('second')));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('after quick exits, a shell that then stays up starts the retries over', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'quit', password: 'pw'));
    String lastDelay() => RegExp(r'Reconnecting in (\d+) s').allMatches(screenText(s)).last.group(1)!;
    await until(tester, () => s.status != SessionStatus.connecting);
    await overTime(tester, () => RegExp(r'Reconnecting in 4 s').hasMatch(screenText(s)), seconds: 20);
    expect(lastDelay(), '4', reason: 'quick exits use up the retries');
    // Fixed on the server: the shell now stays.
    s.updateHost(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw'));
    await tester.pump();
    await connected(tester, s, seconds: 20);
    expect(s.status, SessionStatus.connected);
    await overTime(tester, () => false, seconds: 35); // up for a while
    p.drop();
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 5);
    await settle(tester);
    expect(lastDelay(), '2', reason: 'the retries started over');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a shell that ends at once is not reconnected to forever', (tester) async {
    final sessions = await home(tester);
    final s = sessions.open(hostFor('quit'));
    await until(tester, () => s.status != SessionStatus.connecting);
    // Each login works, and its shell ends at once: the retries still run
    // out, rather than going on for as long as the phone is on.
    await overTime(tester, () => s.status == SessionStatus.closed, seconds: 200);
    expect(s.status, SessionStatus.closed, reason: 'gave up reconnecting');
    expect(said(s), contains('Press Enter or tap ⟳ to reconnect.'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a key passphrase is asked once, not on every reconnect', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-key', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw',
        auth: AuthMethod.key, privateKey: encryptedKey));
    await until(tester, () => find.text('Key passphrase').evaluate().isNotEmpty);
    expect(find.text('Key passphrase'), findsOneWidget);
    await tester.enterText(dialogField(), 'secret');
    await tester.tap(find.text('OK'));
    await tester.pump();
    // The test server takes no keys: the login goes on with the password.
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    p.drop(); // the network drops: reconnecting by itself
    await overTime(tester, () => s.status == SessionStatus.connecting, seconds: 10);
    expect(s.status, SessionStatus.connecting);
    await until(tester, () => s.status == SessionStatus.connected || find.text('Key passphrase').evaluate().isNotEmpty);
    expect(find.text('Key passphrase'), findsNothing, reason: 'the passphrase typed before is still known');
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  Host lockedKey(int port) => Host(id: 'h-key', hostname: '127.0.0.1', port: port, username: 'shell', password: 'pw',
      auth: AuthMethod.key, privateKey: encryptedKey);

  testWidgets('no passphrase is asked for a server that cannot be reached', (tester) async {
    final p = await proxy(tester);
    await tester.runAsync(() => p.mode('down'));
    final sessions = await home(tester);
    final s = sessions.open(lockedKey(p.port));
    await until(tester, () => s.status == SessionStatus.closed || find.text('Key passphrase').evaluate().isNotEmpty);
    expect(find.text('Key passphrase'), findsNothing);
    expect(s.status, SessionStatus.closed);
    expect(said(s), contains('127.0.0.1 refused the connection. Nothing accepts SSH on port ${p.port} there now'));
    // There again: asked, and logged in over a connection made after that.
    await tester.runAsync(() => p.mode('ok'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await until(tester, () => find.text('Key passphrase').evaluate().isNotEmpty);
    await until(tester, () => p.closed() == 1);
    expect((p.count(), p.closed()), (1, 1), reason: 'nothing stays open while you type');
    await tester.enterText(dialogField(), 'secret');
    await tester.tap(find.text('OK'));
    await tester.pump();
    await until(tester, () => s.status != SessionStatus.connecting);
    expect((s.status, p.count()), (SessionStatus.connected, 2));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('no passphrase is asked for before an SSH server greets', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    // Taken, but silent: a machine that hangs, or a VPN in the place of one
    // that is off.
    await tester.runAsync(() => p.mode('hole'));
    var s = sessions.open(lockedKey(p.port));
    await until(tester, () => p.count() == 1);
    await settle(tester);
    expect(find.text('Key passphrase'), findsNothing);
    await tester.pump(const Duration(seconds: 31));
    await settle(tester);
    expect(find.text('Key passphrase'), findsNothing);
    expect(s.status, SessionStatus.closed);
    expect(said(s), contains('127.0.0.1 took the connection, but said nothing in 30 s.'));
    expect(said(s), contains('a VPN may have taken the connection in its place, or port ${p.port} is not for SSH.'));
    for (final (mode, text) in [
      ('hangup', 'closed it without a word.'),
      ('web', 'said: "HTTP/1.1 400 Bad Request". It may be too busy for the moment, or port ${p.port} is not for SSH.'),
      ('echo', 'said: "HTTP/1.0 400 Bad request syntax'),
      ('busy', 'did not greet as an SSH server does, but said: "Exceeded MaxStartups".'),
      ('rst', 'Connection reset by peer'),
      ('rstlate', 'Connection reset by peer'),
    ]) {
      await tester.runAsync(() => p.mode(mode));
      await tester.tap(find.byTooltip('Reconnect').hitTestable());
      await tester.pump();
      await until(tester, () => s.status == SessionStatus.closed || find.text('Key passphrase').evaluate().isNotEmpty);
      expect(find.text('Key passphrase'), findsNothing, reason: mode);
      expect(said(s).split('Connecting to').last, contains(text), reason: mode);
    }
    expect(said(s), isNot(contains('OS Error')));
    // Lines now and then don't make it wait for ever.
    await tester.runAsync(() => p.mode('drip'));
    await tester.tap(find.byTooltip('Reconnect').hitTestable());
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await settle(tester);
      await tester.runAsync(() => p.mode('line'));
      await settle(tester);
      expect(s.status, SessionStatus.connecting, reason: 'after ${i * 9} s');
      await tester.pump(const Duration(seconds: 9));
    }
    await settle(tester);
    expect(s.status, SessionStatus.closed);
    expect(said(s), contains('but said: "wait".'));
    // One that waits for the client to speak first, as when it shares its
    // port with a web server.
    await tester.runAsync(() => p.mode('shy'));
    await tester.tap(find.byTooltip('Reconnect').hitTestable());
    await tester.pump();
    await answer(tester, 'Key passphrase', 'secret');
    await until(tester, () => s.status != SessionStatus.connecting);
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('messages about the connection break between words', (tester) async {
    final p = await proxy(tester);
    await tester.runAsync(() => p.mode('down'));
    final sessions = await home(tester);
    const wide = '服务器一二三四五六七'; // two cells each
    for (final name in ['Lab', wide]) {
      final s = sessions.open(lockedKey(p.port)..label = name);
      await until(tester, () => s.status == SessionStatus.closed);
      final width = terminalOf(s).viewWidth;
      final text = '$name refused the connection. Nothing accepts SSH on port ${p.port} there now: it may be starting up, or a firewall is in between.';
      final lines = screenText(s).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty && text.contains(l)).toList();
      expect(lines.join(' '), text);
      expect(lines.length, greaterThan(1));
      for (final l in lines) {
        expect(l.length + (l.contains(wide) ? wide.length : 0), lessThanOrEqualTo(width), reason: l);
      }
    }
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('what the app says of reconnecting breaks between words too', (tester) async {
    storage['pref_font_h-px'] = '28';
    final p = await proxy(tester);
    await tester.runAsync(() => p.mode('down'));
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw'));
    // No line that the terminal had to break, which would be in a word.
    void broken(String text) {
      final width = terminalOf(s).viewWidth;
      expect(width, lessThan(text.length));
      expect(said(s), contains(text));
      // But an address is a word that may be longer.
      for (final l in screenText(s).split('\n').where((l) => l.contains(' '))) {
        expect(l.length, lessThanOrEqualTo(width), reason: l);
      }
    }

    await until(tester, () => s.status == SessionStatus.closed);
    // The first attempt begins before the terminal knows its width.
    terminalOf(s).write('\x1b[2J\x1b[3J\x1b[H');
    await tester.tap(find.byTooltip('Reconnect').hitTestable());
    await until(tester, () => said(s).contains('to reconnect.'));
    broken('Connecting to 127.0.0.1:${p.port}…');
    broken('Press Enter or tap ⟳ to reconnect.');
    await tester.runAsync(() => p.mode('ok'));
    await tester.tap(find.byTooltip('Reconnect').hitTestable());
    await until(tester, () => s.status == SessionStatus.connected);
    await settle(tester);
    terminalOf(s).write('\x1b[2J\x1b[3J\x1b[H'); // without what the shell wrote
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.reconnecting);
    broken('s… (press Enter or tap ⟳ to retry now)');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a password dialog goes away with its connection', (tester) async {
    final slow = await extraServer(tester, ['--login-timeout', '2'], trust: true);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-slow', hostname: '127.0.0.1', port: slow, username: 'shell'));
    await until(tester, () => find.text('Password').evaluate().isNotEmpty);
    expect(find.text('Password'), findsOneWidget);
    // Left unanswered, the server gives up on the login and closes.
    await until(tester, () => s.status == SessionStatus.closed);
    await tester.pumpAndSettle();
    expect(s.status, SessionStatus.closed);
    expect(find.text('Password'), findsNothing, reason: 'no dialog for a connection that is gone');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Send in the compose bar reconnects a closed session, keeping the message', (tester) async {
    final sessions = await home(tester);
    final good = hostFor('shell');
    final s = sessions.open(good.copy(id: good.id)..port = 1); // refused
    await until(tester, () => s.status == SessionStatus.closed);
    expect(s.status, SessionStatus.closed);
    s.updateHost(good);
    await tester.pump();
    await tester.tap(find.byTooltip('Compose bar').hitTestable());
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Write a message…'), 'hello agent');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected, reason: 'Send reconnected');
    expect(find.text('hello agent'), findsOneWidget, reason: 'the message is kept, to send once connected');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a key exchange the app lacks is named as such', (tester) async {
    final odd = await extraServer(tester, ['--kex', 'curve448-sha512'], trust: true);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-kex', hostname: '127.0.0.1', port: odd, username: 'shell', password: 'pw'));
    // The server hangs up as soon as it sees no key exchange in common; on
    // a busy machine that can reach the app before the server's offer is
    // read, which then looks like a plain closed connection. Try a few
    // times.
    const named = 'Could not set up a secure connection: No matching key exchange algorithm.';
    for (var i = 0; i < 12; i++) {
      if (i > 0) stateOf(s).reconnect();
      await tester.pump();
      for (var j = 0; j < 3 && s.status != SessionStatus.closed; j++) {
        await until(tester, () => s.status == SessionStatus.closed);
      }
      await settle(tester);
      if (said(s).contains(named)) break;
    }
    expect(s.status, SessionStatus.closed, reason: 'not retried');
    expect(said(s), contains(named));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a server that locks you out after a wrong password is not retried', (tester) async {
    final strict = await extraServer(tester, ['--max-auth-tries', '2'], trust: true);
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // Reconnecting to a server with MaxAuthTries 2, with a stale password.
    s.updateHost(Host(id: 'h-px', hostname: '127.0.0.1', port: strict, username: 'shell', password: 'bad'));
    await tester.pump();
    p.drop();
    await until(tester, () => find.text('Password').evaluate().isNotEmpty);
    expect(find.text('Password'), findsOneWidget, reason: 'asked after the saved password failed');
    await tester.enterText(dialogField(), 'worse');
    await tester.tap(find.text('OK'));
    await tester.pump();
    await until(tester, () => s.status != SessionStatus.connecting);
    expect(s.status, SessionStatus.closed, reason: 'no retries after a lockout');
    expect(said(s), contains('the server closed the connection'));
    await overTime(tester, () => find.text('Password').evaluate().isNotEmpty, seconds: 10);
    expect(find.text('Password'), findsNothing, reason: 'not asked again by itself');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a refused password is sent once, and said to be refused by the server', (tester) async {
    final given = <String>[];
    final port = await extraServer(tester, ['--max-auth-tries', '20'], trust: true, given: given);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-pw', label: 'box', hostname: '127.0.0.1', port: port, username: 'shell'));
    expect(await answer(tester, 'Password', '1'), isNot(contains('did not accept')));
    expect(await answer(tester, 'Password', '2'), contains('The server did not accept the password. Try again.'));
    expect(await answer(tester, 'Password', '3'), contains('The server did not accept the password. Try again.'));
    // Then the server asks in its own way.
    expect(await answer(tester, 'shell@127.0.0.1:$port', '4'), isNot(contains('did not accept')));
    expect(await answer(tester, 'shell@127.0.0.1:$port', '5'), contains('The server did not accept the password. Try again.'));
    await answer(tester, 'shell@127.0.0.1:$port', '6');
    await until(tester, () => s.status == SessionStatus.closed);
    expect(said(s), contains('box answered, but did not accept the password. If this worked before'));
    expect(said(s), contains('Otherwise check the user name and the password.'));
    // Reconnecting asks at once, without the refused one going first.
    await tester.tap(find.byTooltip('Reconnect').hitTestable());
    await tester.pump();
    expect(await answer(tester, 'Password', 'pw'), isNot(contains('did not accept')));
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    expect(given, ['1', '2', '3', '4', '5', '6', 'pw'], reason: 'each once');
    await closeHome(tester, sessions);
  }, skip: python == null);

  for (final way in ['password', 'asks']) {
    testWidgets('a password refused before the connection broke is not sent again ($way)', (tester) async {
      final given = <String>[];
      final port = await extraServer(tester, ['--auth', way, '--login-timeout', '3'], trust: true, given: given);
      final sessions = await home(tester);
      final s = sessions.open(Host(id: 'h-pw', hostname: '127.0.0.1', port: port, username: 'shell'));
      final title = way == 'asks' ? 'shell@127.0.0.1:$port' : 'Password';
      await answer(tester, title, 'bad');
      await until(tester, () => find.byType(AlertDialog).evaluate().isNotEmpty);
      expect(find.textContaining('did not accept the password'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await until(tester, () => s.status == SessionStatus.closed); // the server gives up waiting
      }
      expect(s.status, SessionStatus.closed);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Reconnect').hitTestable());
      await tester.pump();
      expect(await answer(tester, title, 'pw'), isNot(contains('did not accept')));
      await until(tester, () => given.length > 1);
      expect(given, ['bad', 'pw']);
      await closeHome(tester, sessions);
    }, skip: python == null);
  }

  testWidgets('reconnecting sends the password typed, not the saved one that was refused', (tester) async {
    final given = <String>[];
    final port = await extraServer(tester, [], trust: true, given: given);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-pw', hostname: '127.0.0.1', port: port, username: 'shell', password: 'old'));
    expect(await answer(tester, 'Password', 'pw'), contains('did not accept the password'));
    await until(tester, () => s.status == SessionStatus.connected);
    expect(given, ['old', 'pw']);
    Future<void> again() async {
      await tester.tap(find.byType(PopupMenuButton<String>).hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Reconnect').hitTestable());
      await tester.pump();
    }

    await again();
    await until(tester, () => s.status == SessionStatus.connected || find.byType(AlertDialog).evaluate().isNotEmpty);
    expect(s.status, SessionStatus.connected);
    expect(given, ['old', 'pw', 'pw']);
    // A password saved since then is newer still.
    s.updateHost(Host(id: 'h-pw', hostname: '127.0.0.1', port: port, username: 'shell', password: 'new'));
    await tester.pump();
    await again();
    await answer(tester, 'Password', null);
    expect(given, ['old', 'pw', 'pw', 'new']);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('the password box says that the server answered, and what the key did', (tester) async {
    final port = await extraServer(tester, [], trust: true);
    final sessions = await home(tester);
    var s = sessions.open(Host(id: 'h-pw', hostname: '127.0.0.1', port: port, username: 'shell'));
    expect(await answer(tester, 'Password', null), allOf(contains('The server has answered, and asks for your password.'), isNot(contains('key'))));
    await until(tester, () => s.status == SessionStatus.closed);
    s = sessions.open(Host(id: 'h-key', hostname: '127.0.0.1', port: port, username: 'shell', auth: AuthMethod.key, privateKey: encryptedKey));
    await answer(tester, 'Key passphrase', 'secret');
    expect(await answer(tester, 'Password', 'bad'), contains('asks for your password. The key alone does not log you in here.'));
    expect(await answer(tester, 'Password', 'pw'), allOf(contains('did not accept the password'), isNot(contains('key'))));
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('cancelling the password is no failed login, and asks nothing more', (tester) async {
    final port = await extraServer(tester, [], trust: true);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-pw', hostname: '127.0.0.1', port: port, username: 'shell'));
    await answer(tester, 'Password', null);
    await until(tester, () => s.status == SessionStatus.closed || find.byType(AlertDialog).evaluate().isNotEmpty);
    expect(find.byType(AlertDialog), findsNothing, reason: 'not asked in another way');
    expect(said(s), contains('Cancelled.'));
    expect(said(s), isNot(contains('did not accept')));
    await closeHome(tester, sessions);
  }, skip: python == null);

  for (final way in ['both', 'asks']) {
    testWidgets('a password and then a one-time password: each its own ($way)', (tester) async {
      final given = <String>[];
      final port = await extraServer(tester, ['--auth', way], trust: true, given: given);
      final sessions = await home(tester);
      final s = sessions.open(Host(id: 'h-2f', label: 'box', hostname: '127.0.0.1', port: port, username: 'shell'));
      final own = 'shell@127.0.0.1:$port'; // the title of the server's own questions
      await answer(tester, way == 'both' ? 'Password' : own, 'pw');
      expect(await answer(tester, own, null), allOf(contains('One-time password'), isNot(contains('did not accept'))));
      await until(tester, () => s.status == SessionStatus.closed);
      expect(said(s), contains('Cancelled.'));
      expect(given, ['pw'], reason: 'the password is not tried as the code');
      // The password was right, and is still known; the code never is.
      await tester.tap(find.byTooltip('Reconnect').hitTestable());
      await tester.pump();
      expect(await answer(tester, own, '1'), allOf(contains('One-time password'), isNot(contains('did not accept'))));
      if (way == 'both') {
        expect(await answer(tester, own, '2'), contains('The server did not accept the answer. Try again.'));
        await answer(tester, own, '3');
        await until(tester, () => s.status == SessionStatus.closed);
        expect(said(s), contains('box answered, but did not accept the answer. If this worked before'));
        expect(said(s), contains('Otherwise check the user name.'));
        await tester.tap(find.byTooltip('Reconnect').hitTestable());
        await tester.pump();
        await answer(tester, own, '123456');
        await until(tester, () => s.status == SessionStatus.connected);
        expect(s.status, SessionStatus.connected);
        expect(given, ['pw', 'pw', '1', '2', '3', 'pw', '123456']);
      } else {
        // It starts over, and doesn't say which of the two was wrong.
        expect(await answer(tester, own, 'bad'), allOf(contains('Password:'), contains('did not accept the password or the code. Try again from the start.')));
        expect(await answer(tester, own, 'pw'), allOf(contains('Password:'), contains('did not accept the password. Try again.')));
        expect(await answer(tester, own, '2'), allOf(contains('One-time password'), isNot(contains('did not accept'))));
        await until(tester, () => s.status == SessionStatus.closed);
        expect(said(s), contains('box answered, but did not accept the password or the code. If this worked before'));
        expect(said(s), contains('Otherwise check the user name and the password.'));
        // Either may have been the wrong one: neither is sent again unasked.
        await tester.tap(find.byTooltip('Reconnect').hitTestable());
        await tester.pump();
        expect(await answer(tester, own, null), allOf(contains('Password:'), isNot(contains('did not accept'))));
        expect(given, ['pw', 'pw', '1', 'bad', 'pw', '2']);
      }
      await closeHome(tester, sessions);
    }, skip: python == null);
  }

  testWidgets('a new password that the server refuses is not put down to the old one', (tester) async {
    final given = <String>[];
    final port = await extraServer(tester, ['--auth', 'change'], trust: true, given: given);
    final sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-new', hostname: '127.0.0.1', port: port, username: 'shell'));
    final own = 'shell@127.0.0.1:$port';
    await answer(tester, own, 'pw');
    expect(await answer(tester, own, 'x'), allOf(contains('New password:'), isNot(contains('did not accept'))));
    expect(await answer(tester, own, 'y'), allOf(contains('New password:'), contains('The server did not accept the answer. Try again.')));
    expect(await answer(tester, own, 'long enough'), contains('The server did not accept the answer. Try again.'));
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    expect(given, ['pw', 'x', 'y', 'long enough']);
    await closeHome(tester, sessions);
  }, skip: python == null);

  test('only the account\'s own password is sent when a server asks', () {
    for (final p in ['Password: ', '(current) UNIX password: ', "x@vscode's password: ", 'Password for newton@box:', 'Password for me@new.code.example.org:']) {
      expect(asksPassword(p), isTrue, reason: p);
    }
    for (final p in ["One-time password (OATH) for `x': ", 'OTP password:', 'New password: ', 'Retype new password: ', 'Verification code: ', 'Password token:']) {
      expect(asksPassword(p), isFalse, reason: p);
    }
  });

  testWidgets('a refused key, no key at all and a lockout are told apart', (tester) async {
    final keys = await extraServer(tester, ['--auth', 'key'], trust: true);
    final sessions = await home(tester);
    var s = sessions.open(Host(id: 'h-1', label: 'box', hostname: '127.0.0.1', port: keys, username: 'shell',
        auth: AuthMethod.key, privateKey: encryptedKey));
    await answer(tester, 'Key passphrase', 'secret');
    await until(tester, () => s.status == SessionStatus.closed);
    expect(said(s), contains('box answered, but did not accept the key. It takes no password.'));
    expect(said(s), contains('accounts or home folders'));
    expect(said(s), contains('Otherwise check the user name and the key.'));

    s = sessions.open(Host(id: 'h-2', label: 'box', hostname: '127.0.0.1', port: keys, username: 'shell'));
    await tester.pump();
    await until(tester, () => s.status == SessionStatus.closed || find.byType(AlertDialog).evaluate().isNotEmpty);
    expect(find.byType(AlertDialog), findsNothing, reason: 'no password is asked for in vain');
    expect(said(s), contains('box does not take a password, and this host has no key.'));

    final strict = await extraServer(tester, ['--max-auth-tries', '1'], trust: true);
    s = sessions.open(Host(id: 'h-3', hostname: '127.0.0.1', port: strict, username: 'shell', password: 'bad'));
    await tester.pump();
    await until(tester, () => s.status == SessionStatus.closed);
    expect(said(s), contains('(Too many authentication failures). If this worked before'));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('the login timeout starts afresh once a question is answered', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    s.updateHost(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell')); // asks every time
    await tester.pump();
    p.drop();
    await until(tester, () => find.text('Password').evaluate().isNotEmpty);
    expect(find.text('Password'), findsOneWidget);
    // Looking the password up takes 45 s (the login timeout ran out at
    // 30 s, with the question still open); then the server takes 20 s more
    // (its answer isn't read during the test's fake seconds). 65 s after
    // the question, the first timeout run would be over; one started afresh
    // at the answer is not.
    for (var i = 0; i < 45; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.enterText(dialogField(), 'pw');
    await tester.tap(find.text('OK'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(screenText(s), isNot(contains('did not finish the login')), reason: 'the time the question waited does not count');
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    expect(screenText(s), isNot(contains('did not finish the login')), reason: 'the time the question waited does not count');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('an attempt given up for a new one does not stop the new one retrying', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.runAsync(() => p.mode('hole'));
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.connecting, seconds: 10);
    await tester.pump(const Duration(seconds: 11));
    await settle(tester, rounds: 1);
    // The host's key is now an encrypted one: the new attempt asks for its
    // passphrase while the old attempt's error comes in.
    s.updateHost(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw',
        auth: AuthMethod.key, privateKey: encryptedKey));
    await tester.pump();
    await tester.runAsync(() => p.mode('ok'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // gives up the stuck attempt
    await until(tester, () => find.text('Key passphrase').evaluate().isNotEmpty);
    expect(find.text('Key passphrase'), findsOneWidget);
    await tester.runAsync(() => p.mode('reset'));
    p.drop();
    await settle(tester, rounds: 5);
    await tester.enterText(dialogField(), 'secret');
    await tester.tap(find.text('OK'));
    await tester.pump();
    await until(tester, () => s.status != SessionStatus.connecting);
    expect(s.status, SessionStatus.reconnecting, reason: 'its cut handshake is retried');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a changed host key turned down on reconnecting is not asked again by itself', (tester) async {
    final other = await extraServer(tester, []); // its own host key
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    // The record for the other server holds another key: CHANGED, as when
    // something in the network pretends to be the server.
    final line = storage['known_hosts_v1']!.trim().split('\n').first;
    final key = line.substring(line.indexOf(' ') + 1);
    storage['known_hosts_v1'] = '${storage['known_hosts_v1']}${SSHKnownHosts.hostName('127.0.0.1', port: other)} $key\n';
    s.updateHost(Host(id: 'h-px', hostname: '127.0.0.1', port: other, username: 'shell', password: 'pw'));
    await tester.pump();
    p.drop(); // reconnecting, to the server that answers with another key
    await until(tester, () => find.text('Host key has CHANGED').evaluate().isNotEmpty);
    expect(find.text('Host key has CHANGED'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await until(tester, () => s.status != SessionStatus.connecting);
    expect(s.status, SessionStatus.closed, reason: 'no retries after a host key turned down');
    expect(screenText(s), contains('Host key not accepted'));
    await overTime(tester, () => find.text('Host key has CHANGED').evaluate().isNotEmpty, seconds: 10);
    expect(find.text('Host key has CHANGED'), findsNothing, reason: 'not asked again by itself');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('after a question that took a while, the attempt is not given up at once', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    s.updateHost(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell')); // asks every time
    await tester.pump();
    p.drop();
    await until(tester, () => find.text('Password').evaluate().isNotEmpty);
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.enterText(dialogField(), 'pw');
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump();
    expect(s.status, SessionStatus.connecting);
    expect(find.byTooltip('Reconnect'), findsNothing, reason: 'the time spent answering was not the attempt being slow');
    await until(tester, () => s.status == SessionStatus.connected);
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Files asked for while reconnecting open after the retry that logs in', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    sessions.showList();
    await tester.pumpAndSettle();
    await tester.runAsync(() => p.mode('down'));
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.reconnecting, seconds: 10);
    expect(s.status, SessionStatus.reconnecting);
    s.show();
    stateOf(s).openFiles(); // as Files from the list does; this attempt fails
    await tester.pump();
    await overTime(tester, () => s.status == SessionStatus.reconnecting, seconds: 10);
    await tester.runAsync(() => p.mode('ok'));
    await connected(tester, s);
    expect(s.status, SessionStatus.connected);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SftpScreen), findsOneWidget, reason: 'the retry that logged in opens them');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets("a file transfer keeps the screen on when another session lets it go", (tester) async {
    final fake = FakeWakelock();
    final real = wakelockPlusPlatformInstance;
    wakelockPlusPlatformInstance = fake;
    addTearDown(() => wakelockPlusPlatformInstance = real);
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell'); // Keep screen on off
    final b = await openSession(tester, sessions, 'wide', keepScreenOn: true);
    stateOf(a).debugTransfer(running: true);
    expect(fake.on, isTrue);
    stateOf(b).disconnect(); // b no longer needs the screen on
    await tester.pump();
    expect(fake.on, isTrue, reason: "a's transfer still needs it");
    stateOf(a).debugTransfer(running: false);
    expect(fake.on, isFalse);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('the screen stays on while any open session wants it', (tester) async {
    final fake = FakeWakelock();
    final real = wakelockPlusPlatformInstance;
    wakelockPlusPlatformInstance = fake;
    addTearDown(() => wakelockPlusPlatformInstance = real);
    final sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell', keepScreenOn: true);
    final b = await openSession(tester, sessions, 'wide', keepScreenOn: true);
    expect(fake.on, isTrue);
    a.close();
    await tester.pumpAndSettle();
    expect(fake.on, isTrue, reason: 'the other session still wants it');
    b.close();
    await tester.pumpAndSettle();
    expect(fake.on, isFalse);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('connecting, taps, long-presses, swipes and the keys row never open the keyboard', (tester) async {
    tester.testTextInput.log.clear();
    await open(tester, 'shell');
    expect(keyboardCalls(tester), isEmpty, reason: 'after connecting');
    expect(terminalFocused(), isTrue, reason: 'a hardware keyboard still types into the terminal');

    final center = tester.getCenter(terminal());
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(keyboardCalls(tester), isEmpty, reason: 'after a tap');
    expect(find.textContaining('keyboard button'), findsOneWidget, reason: 'the first tap explains the button');
    expect(tester.getBottomLeft(find.textContaining('keyboard button')).dy, lessThan(tester.getTopLeft(find.text('Esc')).dy),
        reason: 'messages stay clear of the keys row');

    await slowSwipe(tester, center, const Offset(0, 300));
    expect(keyboardCalls(tester), isEmpty, reason: 'after a swipe');

    await tester.longPressAt(center);
    await tester.pumpAndSettle();
    expect(keyboardCalls(tester), isEmpty, reason: 'after a long press');

    await tester.fling(terminal(), const Offset(0, -400), 2000);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Esc'));
    await tester.pumpAndSettle();
    expect(keyboardCalls(tester), isEmpty, reason: 'after the keys row');
    await settle(tester);
    expect(sent('shell'), '\x1b', reason: 'only the Esc key reached the server');
    await close(tester);
  }, skip: python == null);

  testWidgets('the keyboard button shows and hides the keyboard, and follows the system', (tester) async {
    await open(tester, 'shell');
    tester.testTextInput.log.clear();

    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    expect(keyboardCalls(tester), containsAll(['TextInput.setClient', 'TextInput.show']));
    final config = tester.testTextInput.log.firstWhere((c) => c.method == 'TextInput.setClient').arguments[1] as Map;
    expect(config['autocorrect'], isFalse);
    expect(find.byTooltip('Hide keyboard'), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, isTrue);

    tester.testTextInput.enterText('  ls'); // xterm's two spaces, then the text
    await settle(tester);
    expect(sent('shell'), 'ls');

    // A tap while it is open leaves it open.
    await tester.tapAt(tester.getCenter(terminal()));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide keyboard'), findsOneWidget);

    tester.testTextInput.log.clear();
    await tester.tap(find.byTooltip('Hide keyboard'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.log.map((c) => c.method), contains('TextInput.hide'));
    expect(tester.testTextInput.hasAnyClients, isFalse);
    expect(find.byTooltip('Show keyboard'), findsOneWidget);
    expect(terminalFocused(), isTrue);

    // A menu borrows the focus and gives it back, with the keyboard.
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 300)); // outside the menu: closes it
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide keyboard'), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    await tester.tap(find.byTooltip('Hide keyboard'));
    await tester.pumpAndSettle();

    // Open again, then the system's back gesture closes it.
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 800);
    await tester.pump();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Show keyboard'), findsOneWidget, reason: 'the button follows');
    expect(tester.testTextInput.hasAnyClients, isFalse);

    tester.testTextInput.log.clear();
    await tester.tapAt(tester.getCenter(terminal()));
    await tester.pumpAndSettle();
    expect(keyboardCalls(tester), isEmpty, reason: 'and a tap does not bring it back');
    await close(tester);
  }, skip: python == null);

  testWidgets('the button follows a floating keyboard, which takes no room', (tester) async {
    Future<void> android(bool visible) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SoftKeyboard.channel.name, SoftKeyboard.channel.codec.encodeMethodCall(MethodCall('visible', visible)), (_) {});
      await tester.pump();
    }

    await open(tester, 'shell');
    addTearDown(() => android(false));
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    await android(true);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Hide keyboard'), findsOneWidget);

    // It is changed for another keyboard: gone for a moment only.
    await android(false);
    await tester.pump(const Duration(milliseconds: 100));
    await android(true);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Hide keyboard'), findsOneWidget);

    // It took room before it was made to float: that is not closing it.
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide keyboard'), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, isTrue);

    // Its own key hides it.
    await android(false);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Show keyboard'), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, isFalse);

    // One that goes just before it is asked for again doesn't take it away.
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    await android(true);
    await tester.tap(find.byTooltip('Hide keyboard'));
    await tester.pump();
    await android(false);
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide keyboard'), findsOneWidget);

    // A menu that covers it closes it only for as long.
    await android(true);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await android(false);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(const Offset(20, 300));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide keyboard'), findsOneWidget);
    await close(tester);
  }, skip: python == null);

  testWidgets('only Gboard is asked for the field in which it corrects nothing', (tester) async {
    Map<dynamic, dynamic> config() =>
        (tester.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setClient').arguments as List)[1] as Map;
    String type() => (config()['inputType'] as Map)['name'] as String;
    Future<void> android(Object? name) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SoftKeyboard.channel.name, SoftKeyboard.channel.codec.encodeMethodCall(MethodCall('name', name)), (_) {});
      await tester.pump();
    }

    await open(tester, 'shell');
    addTearDown(() => android(null));
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    expect(type(), 'TextInputType.text');
    await android('com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME');
    expect(type(), 'TextInputType.url');
    expect(config()['enableSuggestions'], isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    // Its name is one letter group away from that of Android's own.
    for (final other in ['com.android.inputmethod.latin/.LatinIME', 'com.google.android.inputmethod.latin.other/.IME', null]) {
      await android('com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME');
      await android(other);
      expect(type(), 'TextInputType.text', reason: '$other');
    }
    await close(tester);
  }, skip: python == null);

  testWidgets('the keyboard suggests words, and a key from the keys row doesn\'t overtake or repeat them', (tester) async {
    Map<dynamic, dynamic> config() =>
        (tester.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setClient').arguments as List)[1] as Map;
    void keyboard(String text, {int? from}) => tester.testTextInput.updateEditingValue(TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
          composing: from == null ? TextRange.empty : TextRange(start: from, end: text.length),
        ));
    // Longer than letters may still come in for the forgotten word.
    Future<void> later() => tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));

    await open(tester, 'shell');
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    expect(config()['enableSuggestions'], isTrue);

    keyboard('  cd ind', from: 5); // in the middle of a word
    await tester.tap(find.text('Tab'));
    await settle(tester);
    expect(sent('shell'), 'cd ind\t');
    await later();
    keyboard('  sr', from: 2);
    keyboard('  src ');
    await settle(tester);
    expect(sent('shell'), 'cd ind\tsrc ', reason: 'nothing of the word before Tab comes again');

    // Ctrl takes the first letter, and that is no letter on the line.
    await tester.tap(find.text('Ctrl'));
    await tester.pump();
    keyboard('  src c', from: 6);
    await settle(tester);
    expect(sent('shell'), 'cd ind\tsrc \x03');
    await later();
    keyboard('  ls', from: 2);
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await settle(tester);
    expect(sent('shell'), 'cd ind\tsrc \x03ls\r');
    await later();
    keyboard('  l');
    await settle(tester);
    expect(sent('shell'), 'cd ind\tsrc \x03ls\rl');

    // Alt or Ctrl after a word: the keyboard starts anew, with no space to
    // add. They wait for a key: a whole word is none.
    for (final (key, code) in [('Alt', '\x1bb'), ('Ctrl', '\x02')]) {
      await later();
      keyboard('  hello');
      await settle(tester);
      final before = sent('shell');
      expect(before, endsWith('hello'));
      await tester.tap(find.text(key));
      await tester.pump();
      expect((tester.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setEditingState').arguments as Map)['text'], '  ');
      await later();
      tester.testTextInput.log.clear();
      keyboard('  please ');
      expect(tester.testTextInput.log, isEmpty, reason: 'the word is still the one on the line');
      keyboard('  please b', from: 9);
      await settle(tester);
      expect(sent('shell'), '${before}please $code');
    }

    // Turned off in the menu, and it stays off.
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Word suggestions'));
    await tester.pumpAndSettle();
    expect(storage['pref_suggestions'], 'false');
    expect(config()['enableSuggestions'], isFalse);
    await close(tester);
    await open(tester, 'shell');
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    expect(config()['enableSuggestions'], isFalse);
    await close(tester);
  }, skip: python == null);

  testWidgets('a tap in another pane ends the word, the wheel doesn\'t', (tester) async {
    String keyboardText() => (tester.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setEditingState').arguments as Map)['text'] as String;
    await open(tester, 'mouse');
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('  fix the bug');
    await settle(tester);
    tester.testTextInput.log.clear();
    await tester.drag(terminal(), const Offset(0, 200));
    await settle(tester);
    expect(sent('mouse'), contains('\x1b[<64;'));
    expect(tester.testTextInput.log.where((c) => c.method == 'TextInput.setEditingState'), isEmpty);
    await tester.tapAt(tester.getCenter(terminal()));
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(sent('mouse'), contains('\x1b[<0;'));
    expect(keyboardText(), '  ');
    await close(tester);
  }, skip: python == null);

  testWidgets('a new connection starts with no word begun before the drop', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.tap(find.byTooltip('Show keyboard').hitTestable());
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('  hel');
    await settle(tester, rounds: 2);
    String keyboardText() => (tester.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setEditingState').arguments as Map)['text'] as String;
    tester.testTextInput.log.removeWhere((c) => c.method == 'TextInput.setEditingState');
    p.drop();
    await overTime(tester, () => s.status == SessionStatus.reconnecting);
    await connected(tester, s);
    expect(s.status, SessionStatus.connected);
    expect(find.byTooltip('Hide keyboard').hitTestable(), findsOneWidget, reason: 'the keyboard stayed open');
    expect(keyboardText(), '  ', reason: 'the new shell never got "hel"');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('no suggestions while a password is asked for', (tester) async {
    Map<dynamic, dynamic> config() =>
        (tester.testTextInput.log.lastWhere((c) => c.method == 'TextInput.setClient').arguments as List)[1] as Map;
    await open(tester, 'wide');
    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    expect(config()['enableSuggestions'], isTrue);
    final t = tester.widget<TouchTerminal>(terminal()).terminal;
    t.write('sudo true\r\n[sudo] password for me: ');
    await tester.pumpAndSettle();
    expect(config()['enableSuggestions'], isFalse);
    expect(tester.testTextInput.isVisible, isTrue, reason: 'the keyboard stays');
    t.write('*');
    await tester.pumpAndSettle();
    expect(config()['enableSuggestions'], isFalse, reason: 'nor from its second letter on');
    // Half of what zellij draws, and then the rest.
    int attached() => tester.testTextInput.log.where((c) => c.method == 'TextInput.setClient').length;
    final before = attached();
    for (var i = 0; i < 3; i++) {
      t.write('\x1b7\x1b[1;1Hstatus');
      await tester.pump(const Duration(milliseconds: 300));
      t.write('\x1b8');
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 600));
    expect(attached(), before);
    t.write('\r\n\$ ');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(config()['enableSuggestions'], isTrue);
    // Not while the user goes on typing.
    t.write('Password: ');
    await tester.pumpAndSettle();
    expect(config()['enableSuggestions'], isFalse);
    t.write('\r\n\$ ');
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      tester.testTextInput.enterText('  l');
    }
    expect(config()['enableSuggestions'], isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(config()['enableSuggestions'], isTrue);
    // A question that the user writes is no prompt.
    tester.testTextInput.enterText('  about the token: ');
    t.write('about the token: ');
    await tester.pumpAndSettle();
    expect(config()['enableSuggestions'], isTrue);
    await close(tester);
  }, skip: python == null);

  testWidgets('a hardware keyboard types into the terminal while the on-screen one is hidden', (tester) async {
    tester.testTextInput.log.clear();
    await open(tester, 'shell');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(sent('shell'), 'l\r');
    expect(keyboardCalls(tester), isEmpty);
    await close(tester);
  }, skip: python == null);

  testWidgets('the compose bar keeps the keyboard while the terminal is scrolled', (tester) async {
    await open(tester, 'shell');
    // As when the screen opens with nothing focused yet.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.tap(find.byTooltip('Compose bar'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide keyboard'), findsOneWidget, reason: 'the compose bar has the keyboard');

    await slowSwipe(tester, tester.getCenter(terminal()), const Offset(0, 300));
    await tester.tapAt(tester.getCenter(terminal()));
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, isNot(predicate((n) => terminalFocused())));
    expect(find.byTooltip('Hide keyboard'), findsOneWidget);

    await tester.tap(find.byTooltip('Hide keyboard'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Show keyboard'), findsOneWidget);
    expect(terminalFocused(), isTrue);
    await close(tester);
  }, skip: python == null);

  testWidgets('with the mouse on, a swipe sends one wheel event per three lines, and a tap a click', (tester) async {
    await open(tester, 'mouse');
    final center = tester.getCenter(terminal());
    const distance = 400.0;

    await slowSwipe(tester, center, const Offset(0, -distance)); // finger up: later lines
    await settle(tester);
    final up = sent('mouse');
    final events = wheel.allMatches(up).toList();
    final lines = distance / lineHeight();
    expect(events, isNotEmpty);
    expect(events.every((m) => m.group(1) == '65'), isTrue, reason: 'wheel down');
    expect(events.length, lessThanOrEqualTo(lines / 3 + 1), reason: 'not one per line');
    expect(events.length, greaterThanOrEqualTo(lines / 3 - 2));
    expect(press.hasMatch(up), isFalse, reason: 'the swipe was no click');
    expect(up.replaceAll(wheel, ''), isEmpty, reason: 'nothing else, no arrow keys');
    final wheelCell = RegExp(r';(\d+;\d+)M').firstMatch(events.first.group(0)!)!.group(1);

    input.clear();
    await slowSwipe(tester, center, const Offset(0, 200));
    await settle(tester);
    expect(wheel.allMatches(sent('mouse')).every((m) => m.group(1) == '64'), isTrue, reason: 'wheel up');

    // Sticky Ctrl is for the next key, not for the click.
    input.clear();
    await tester.tap(find.text('Ctrl'));
    await tester.pump();
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await settle(tester);
    final click = sent('mouse');
    expect(press.firstMatch(click)?.start, 0, reason: 'a press, unchanged: $click');
    // The swipe's wheel events went to the cell where it started, the same
    // cell a tap there clicks (zellij scrolls the pane under the finger).
    expect(RegExp(r'<0;(\d+;\d+)M').firstMatch(click)!.group(1), wheelCell);
    expect(release.hasMatch(click), isTrue);
    expect(click.endsWith('\x03'), isTrue, reason: 'then Ctrl+C');
    await close(tester);
  }, skip: python == null);

  testWidgets('the first swipe after re-entering a program or a pinch scrolls a step, the right way', (tester) async {
    await open(tester, 'mouse');
    final center = tester.getCenter(terminal());
    final t = tester.widget<TouchTerminal>(terminal()).terminal;

    /// Scrolls a long way down (finger up), as through a long agent session,
    /// then [change]s something, then swipes a few lines up: that must send
    /// a wheel-up step or two, not a burst left from before.
    Future<void> check(String what, Future<void> Function() change) async {
      for (var i = 0; i < 4; i++) {
        await slowSwipe(tester, center, const Offset(0, -500));
      }
      await settle(tester);
      expect(wheel.allMatches(sent('mouse')), isNotEmpty);
      await change();
      input.clear();
      await slowSwipe(tester, center, Offset(0, lineHeight() * 4)); // a few lines up
      await settle(tester);
      final events = wheel.allMatches(sent('mouse')).map((m) => m.group(1)).toList();
      expect(events, isNotEmpty, reason: what);
      expect(events, everyElement('64'), reason: '$what: wheel up only: $events');
      expect(events.length, lessThanOrEqualTo(2), reason: '$what: a step or two, not a burst: $events');
    }

    // The program leaves the alternate screen and comes back (zellij
    // detached and attached again, vim quit and reopened).
    await check('after re-entering', () async {
      t.write('\x1b[?1049l'); // back in the shell for a while
      await tester.pumpAndSettle();
      t.write('\x1b[?1049h\x1b[?1000h\x1b[?1006h');
      await tester.pumpAndSettle();
    });
    // The same, both arriving before the next frame (a burst after a stall).
    await check('after re-entering within one frame', () async {
      t.write('\x1b[?1049l');
      t.write('\x1b[?1049h\x1b[?1000h\x1b[?1006h');
      await tester.pumpAndSettle();
    });
    // A pinch to a smaller and to a larger font.
    for (final size in [10.0, 24.0]) {
      await check('after a pinch to $size pt', () async {
        tester.widget<TouchTerminal>(terminal()).onFontSize(size);
        await tester.pumpAndSettle();
        await settle(tester);
        expect(tester.widget<TouchTerminal>(terminal()).fontSize, size);
      });
    }
    await close(tester);
  }, skip: python == null);

  testWidgets('a program re-entered in the middle of a swipe gets no burst from before', (tester) async {
    await open(tester, 'mouse');
    final center = tester.getCenter(terminal());
    final t = tester.widget<TouchTerminal>(terminal()).terminal;
    for (var i = 0; i < 4; i++) {
      await slowSwipe(tester, center, const Offset(0, -500)); // a long way down
    }
    await settle(tester);

    // A swipe up (finger down), during which zellij's exit and re-attach
    // arrive in two pieces before the next frame.
    input.clear();
    final g = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 200));
    for (var i = 0; i < 3; i++) {
      await g.moveBy(Offset(0, lineHeight()));
      await tester.pump(const Duration(milliseconds: 16));
    }
    t.write('\x1b[?1049l');
    t.write('\x1b[?1049h\x1b[?1000h\x1b[?1006h');
    await g.moveBy(Offset(0, lineHeight())); // before the next frame
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 3; i++) {
      await g.moveBy(Offset(0, lineHeight()));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    await settle(tester);
    final events = wheel.allMatches(sent('mouse')).map((m) => m.group(1)).toList();
    expect(events, everyElement('64'), reason: 'wheel up only: $events');
    expect(events.length, lessThanOrEqualTo(4), reason: 'a few steps, not a burst: $events');
    await close(tester);
  }, skip: python == null);

  testWidgets('swipes still scroll the program after the terminal is rebuilt', (tester) async {
    await open(tester, 'mouse');
    final center = tester.getCenter(terminal());

    Future<void> expectWheel(String after) async {
      input.clear();
      await slowSwipe(tester, center, const Offset(0, -300));
      await settle(tester);
      expect(wheel.allMatches(sent('mouse')), isNotEmpty, reason: 'wheel events after $after');
    }

    ScrollBehavior behavior() => tester
        .widget<ScrollConfiguration>(find.descendant(of: terminal(), matching: find.byType(ScrollConfiguration)).first)
        .behavior;
    final before = behavior();

    // Each of these rebuilds the terminal. The scroll behaviour must stay the
    // same (or equal), or the scroll view gets a new position that xterm
    // never listens to, and swipes stop reaching zellij for good.
    await tester.tap(find.text('Ctrl'));
    await tester.pump();
    await tester.tap(find.text('Ctrl'));
    await tester.pump();
    expect(identical(behavior(), before), isTrue, reason: 'the same scroll behaviour after a rebuild');
    await expectWheel('toggling Ctrl');

    await tester.tap(find.byTooltip('Show keyboard'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hide keyboard'));
    await tester.pumpAndSettle();
    await expectWheel('showing and hiding the keyboard');

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terminal width…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('At least 160 columns'));
    await tester.pumpAndSettle();
    await settle(tester);
    expect(sizes['mouse']!.last.$1, 160);
    await expectWheel('making the terminal wider');
    await close(tester);
  }, skip: python == null);

  testWidgets('swipes still scroll the program after a dark-mode switch or a new pixel ratio', (tester) async {
    await open(tester, 'mouse', themed: true);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    Future<void> expectWheel(String after) async {
      input.clear();
      await slowSwipe(tester, tester.getCenter(terminal()), const Offset(0, -300));
      await settle(tester);
      expect(wheel.allMatches(sent('mouse')), isNotEmpty, reason: 'wheel events after $after');
    }

    // Each gives xterm's scroll view a new scroll position (the theme and
    // the pixel ratio are things a Scrollable depends on); its listener must
    // follow, or swipes stop reaching zellij for good.
    await expectWheel('opening');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    await expectWheel('switching to dark mode');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    await expectWheel('switching back to light mode');
    tester.view.devicePixelRatio = 3.0;
    await tester.pumpAndSettle();
    await settle(tester);
    await expectWheel('a new pixel ratio');
    await close(tester);
  }, skip: python == null);

  test('the scroll physics compare equal when rebuilt from the same parent', () {
    const parent = BouncingScrollPhysics(parent: RangeMaintainingScrollPhysics());
    // Not const: a build makes a new object each time.
    final a = OnlyWhenScrollablePhysics(parent: [parent].first);
    final b = OnlyWhenScrollablePhysics(parent: [parent].first);
    expect(identical(a, b), isFalse);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a == const OnlyWhenScrollablePhysics(parent: ClampingScrollPhysics()), isFalse);
    expect(a == const OnlyWhenScrollablePhysics(), isFalse);
  });

  testWidgets("a mouse's wheel scrolls where its pointer is, not where a finger last touched", (tester) async {
    await open(tester, 'mouse');
    final rect = tester.getRect(terminal());
    final touched = rect.topLeft + const Offset(40, 60);
    final pointer = rect.center + const Offset(60, 120);

    // The cells a tap clicks at the two places.
    Future<String?> tapCell(Offset at) async {
      input.clear();
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      await settle(tester);
      return RegExp(r'<0;(\d+;\d+)M').firstMatch(sent('mouse'))?.group(1);
    }

    final pointerCell = await tapCell(pointer);
    final touchedCell = await tapCell(touched); // and the last touch is here
    expect(touchedCell, isNotNull);
    expect(pointerCell, isNot(touchedCell));

    // Then a mouse wheel turns with its pointer elsewhere.
    input.clear();
    final mouse = TestPointer(7, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(pointer));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    await tester.pumpAndSettle();
    await settle(tester);
    final events = wheel.allMatches(sent('mouse')).toList();
    expect(events, isNotEmpty);
    expect(RegExp(r';(\d+;\d+)M').firstMatch(events.first.group(0)!)!.group(1), pointerCell);
    await close(tester);
  }, skip: python == null);

  testWidgets('in a full-screen program without the mouse, a swipe sends nothing and says why', (tester) async {
    await open(tester, 'alt');
    await slowSwipe(tester, tester.getCenter(terminal()), const Offset(0, -300));
    await settle(tester);
    expect(sent('alt'), isEmpty, reason: 'no arrow keys');
    expect(find.textContaining("doesn't scroll by swiping"), findsOneWidget);
    await close(tester);
  }, skip: python == null);

  testWidgets('a swipe scrolls back through the output; a button jumps to the end', (tester) async {
    await open(tester, 'shell');
    expect(find.byTooltip('Jump to the end'), findsNothing);
    await tester.fling(terminal(), const Offset(0, 600), 3000);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Jump to the end'), findsOneWidget);
    await tester.tap(find.byTooltip('Jump to the end'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Jump to the end'), findsNothing);
    expect(sent('shell'), isEmpty, reason: 'the button is no tap on the terminal');
    await close(tester);
  }, skip: python == null);

  testWidgets('pinching sets the font size once, when the fingers lift', (tester) async {
    final host = await open(tester, 'shell');
    final before = sizes['shell']!.last;
    final center = tester.getCenter(terminal());
    final a = await tester.startGesture(center - const Offset(0, 50));
    final b = await tester.startGesture(center + const Offset(0, 50), pointer: 9);
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(0, -10));
      await b.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await settle(tester, rounds: 3);
    expect(find.textContaining('pt ·'), findsOneWidget, reason: 'the new size is previewed');
    expect(sizes['shell']!.last, before, reason: 'the server is not resized during the pinch');
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    await settle(tester);
    expect(storage['pref_font_${host.id}'], '28.0'); // 100 → 300 px apart: 3 × 14, at most 32...
    expect(find.textContaining('pt ·'), findsNothing);
    expect(sizes['shell']!.length, 2, reason: 'one resize');
    expect(sizes['shell']!.last.$1, lessThan(before.$1));
    await close(tester);
  }, skip: python == null);

  testWidgets('a wider terminal pans sideways and back to the cursor when typing', (tester) async {
    final host = await open(tester, 'wide');
    final columns = sizes['wide']!.last.$1;
    expect(columns, lessThan(80), reason: 'a phone fits fewer than 80 columns');

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terminal width…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('At least 160 columns'));
    await tester.pumpAndSettle();
    await settle(tester);
    expect(sizes['wide']!.last.$1, 160);
    expect(storage['pref_columns_${host.id}'], '160');
    expect(find.textContaining('160 columns'), findsOneWidget, reason: 'the app bar says so');

    ScrollPosition sideways() => tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .firstWhere((s) => s.position.axis == Axis.horizontal && s.widget.controller != null)
        .position;
    await slowSwipe(tester, tester.getCenter(terminal()), const Offset(-300, 0));
    expect(sideways().pixels, greaterThan(250));

    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await tester.pump();
    expect(sideways().pixels, 0, reason: 'back to the prompt, at the left');
    await settle(tester);
    expect(sent('wide'), 'x');

    // A paste (here bracketed, as in Claude Code or a shell) also brings the
    // view back to the cursor.
    await slowSwipe(tester, tester.getCenter(terminal()), const Offset(-300, 0));
    expect(sideways().pixels, greaterThan(250));
    final t = tester.widget<TouchTerminal>(terminal()).terminal;
    t.write('\x1b[?2004h');
    t.paste('hi');
    await tester.pump();
    expect(sideways().pixels, 0, reason: 'a paste pans back to the cursor');
    await close(tester);
  }, skip: python == null);

  group('TouchWheelMouseHandler', () {
    String? wheelAt(TouchWheelMouseHandler h, TerminalMouseButton b, Terminal t) => h(TerminalMouseEvent(
          button: b,
          buttonState: TerminalMouseButtonState.down,
          position: const CellOffset(1, 1),
          state: t,
          platform: TerminalTargetPlatform.android,
        ));

    test('passes one wheel event in three, starting with the first', () {
      final t = Terminal()..write('\x1b[?1000h\x1b[?1006h');
      final h = TouchWheelMouseHandler();
      final out = [for (var i = 0; i < 7; i++) wheelAt(h, TerminalMouseButton.wheelDown, t)];
      expect(out.map((o) => o != null), [true, false, false, true, false, false, true]);
      expect(out.first, '\x1b[<65;2;2M', reason: 'the wheel, not Shift+wheel (69)');
      // A change of direction scrolls at once.
      expect(wheelAt(h, TerminalMouseButton.wheelUp, t), '\x1b[<64;2;2M');
    });

    test('clicks pass unchanged; nothing without mouse reporting', () {
      final t = Terminal()..write('\x1b[?1000h\x1b[?1006h');
      final h = TouchWheelMouseHandler();
      expect(
        h(TerminalMouseEvent(
          button: TerminalMouseButton.left,
          buttonState: TerminalMouseButtonState.down,
          position: const CellOffset(0, 0),
          state: t,
          platform: TerminalTargetPlatform.android,
        )),
        '\x1b[<0;1;1M',
      );
      expect(wheelAt(TouchWheelMouseHandler(), TerminalMouseButton.wheelDown, Terminal()), isNull);
    });

    test('each new touch scrolls at once, even in the same direction', () {
      final t = Terminal()..write('\x1b[?1000h\x1b[?1006h');
      final h = TouchWheelMouseHandler();
      expect(wheelAt(h, TerminalMouseButton.wheelDown, t), isNotNull);
      expect(wheelAt(h, TerminalMouseButton.wheelDown, t), isNull); // same swipe
      h.touchStarted(const CellOffset(1, 1)); // a new, short swipe
      expect(wheelAt(h, TerminalMouseButton.wheelDown, t), isNotNull);
    });

    test('the wheel is reported where the finger touched', () {
      final t = Terminal()..write('\x1b[?1000h\x1b[?1006h');
      final h = TouchWheelMouseHandler()..touchStarted(const CellOffset(30, 5));
      // xterm's own position for the wheel is computed from the screen
      // position, rows too low; the touched cell is used instead.
      expect(wheelAt(h, TerminalMouseButton.wheelUp, t), '\x1b[<64;31;6M');
    });

    test('rows count from the top of the screen, not of the scrollback', () {
      final t = Terminal(maxLines: 1000);
      for (var i = 0; i < 100; i++) {
        t.write('line $i\r\n');
      }
      t.write('\x1b[?1000h\x1b[?1006h'); // e.g. fzf --height, in the main screen
      final top = t.buffer.lines.length - t.viewHeight;
      expect(top, greaterThan(0));
      final h = TouchWheelMouseHandler();
      String? click(int row) => h(TerminalMouseEvent(
            button: TerminalMouseButton.left,
            buttonState: TerminalMouseButtonState.down,
            position: CellOffset(4, row),
            state: t,
            platform: TerminalTargetPlatform.android,
          ));
      expect(click(top + 2), '\x1b[<0;5;3M', reason: 'the third row on screen');
      // Scrolled back above the screen: no such row for the program, so no
      // click (the tap is a plain tap), not one on the screen's top row.
      expect(click(top - 1), isNull);
      h.touchStarted(CellOffset(4, top + 7));
      expect(wheelAt(h, TerminalMouseButton.wheelDown, t), '\x1b[<65;5;8M');
    });
  });

  test("the terminal's own replies are not typing", () {
    for (final reply in [
      '\x1b[?1;2c',
      '\x1b[>0;276;0c',
      '\x1b[24;80R',
      '\x1b[0n',
      '\x1b[8;24;80t', // window size
      '\x1b]11;rgb:0000/0000/0000\x1b\\',
    ]) {
      expect(isAutomaticReply(reply), isTrue, reason: reply);
      expect(isTerminalReport(reply), isTrue, reason: reply);
    }
    for (final typed in ['a', '\x1b[A', '\x1b[3~', '\r', '\x1bOR', '\x1bP', '\x1b]']) { // Alt+P, Alt+]
      expect(isAutomaticReply(typed), isFalse, reason: typed);
      expect(isTerminalReport(typed), isFalse, reason: typed);
    }
  });

  test('mouse reports in each encoding', () {
    const at = CellOffset(0, 0); // top left: column 1, row 1
    expect(mouseReport(0, at, MouseReportMode.sgr), '\x1b[<0;1;1M');
    expect(mouseReport(0, at, MouseReportMode.sgr, release: true), '\x1b[<0;1;1m');
    expect(mouseReport(0, at, MouseReportMode.normal), '\x1b[M !!', reason: 'row 1, not 2');
    expect(mouseReport(0, at, MouseReportMode.normal, release: true), '\x1b[M#!!');
    expect(mouseReport(65, at, MouseReportMode.normal), '\x1b[Ma!!');
    expect(mouseReport(64, at, MouseReportMode.urxvt), '\x1b[96;1;1M');
    expect(mouseReport(0, const CellOffset(230, 0), MouseReportMode.normal), isNull);
  });

  test('terminal width: fit, or at least the columns asked for', () {
    const cell = Size(10, 20);
    expect(terminalWidth(columns: 0, available: 400, cell: cell), 400);
    expect(terminalWidth(columns: 80, available: 400, cell: cell), 80 * 10 + 8.5);
    expect(terminalWidth(columns: 30, available: 400, cell: cell), 400, reason: 'never narrower than the screen');
    expect(columnsIn(terminalWidth(columns: 120, available: 400, cell: cell), cell), 120);
    expect(isTerminalReport('\x1b[<0;1;1M'), isTrue);
    expect(isTerminalReport('\x1b[200~hi\x1b[201~'), isTrue);
    expect(isTerminalReport('c'), isFalse);
  });

  // ---------------------------------------- the app closed by the system

  /// The app started again after the system closed it: no goodbye, only
  /// what was stored is left.
  Future<Sessions> startAgain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 11)); // it ran for a while
    final kept = Map.of(storage);
    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 3);
    storage
      ..clear()
      ..addAll(kept);
    return home(tester);
  }

  /// The app closed by the system while it is away; [home] starts it again.
  Future<void> closedBySystem(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 11));
    final kept = Map.of(storage); // what this one does from here on never happened
    await comeBack(tester);
    await tester.pumpWidget(const SizedBox());
    await settle(tester, rounds: 3);
    storage
      ..clear()
      ..addAll(kept);
  }

  testWidgets('sessions open when the system closed the app open again, the same one on screen', (tester) async {
    await Store.saveHosts([hostFor('shell'), hostFor('mouse'), hostFor('wide')]);
    var sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    final b = await openSession(tester, sessions, 'mouse');
    await openSession(tester, sessions, 'wide');
    b.show();
    await tester.pump();
    sessions = await startAgain(tester);
    expect([for (final s in sessions.all) s.host.id], ['h-shell', 'h-mouse', 'h-wide']);
    expect(sessions.current?.host.id, 'h-mouse');
    await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));
    expect(sessions.all.map((s) => s.status), everyElement(SessionStatus.connected));

    // On the list, it is the list again; a session closed stays closed.
    sessions.close(sessions.forHost('h-wide')!);
    sessions.showList();
    await tester.pump();
    sessions = await startAgain(tester);
    expect([for (final s in sessions.all) s.host.id], ['h-shell', 'h-mouse']);
    expect(sessions.current, isNull);
    await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));

    sessions.closeAll();
    await tester.pump();
    sessions = await startAgain(tester);
    expect(sessions.isEmpty, isTrue);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a host deleted meanwhile, or a list that cannot be read, does not stop the others', (tester) async {
    await Store.saveHosts([hostFor('shell')]);
    storage['pref_open_sessions'] = '{"ids":["gone","h-shell"],"current":"gone"}';
    var sessions = await home(tester);
    expect([for (final s in sessions.all) s.host.id], ['h-shell']);
    expect(sessions.current, isNull);
    await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));
    await closeHome(tester, sessions);
    storage['pref_open_sessions'] = '{"ids":["gone"],"current":"gone"}';
    sessions = await home(tester);
    expect(sessions.isEmpty, isTrue);
    expect(storage.containsKey('pref_open_sessions'), isFalse, reason: 'not looked for again');
    await closeHome(tester, sessions);
    storage['pref_open_sessions'] = '[broken';
    sessions = await home(tester);
    expect(sessions.isEmpty, isTrue);
    expect(tester.takeException(), isNull);
    expect(find.text('Pocket SSH'), findsOneWidget);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a message being written is still there after the system closed the app', (tester) async {
    await Store.saveHosts([hostFor('shell')]);
    var sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    var field = await composeOpen(tester);
    await tester.enterText(field, 'a long message, half writ');
    await tester.pump(const Duration(seconds: 1)); // while typing, once a second
    await tester.pump();
    expect((await Store.draft('h-shell')).text, 'a long message, half writ');
    await tester.enterText(field, 'a long message, half written');
    await goAway(tester);
    await tester.pump();
    expect((await Store.draft('h-shell')).text, 'a long message, half written', reason: 'at once on leaving the app');
    await comeBack(tester);

    sessions = await startAgain(tester);
    await until(tester, () => sessions.current?.status == SessionStatus.connected);
    field = find.widgetWithText(TextField, 'Write a message…');
    expect(tester.widget<TextField>(field).controller!.text, 'a long message, half written');
    expect(find.textContaining('did not arrive'), findsNothing);

    // Sent and confirmed, nothing is kept.
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(milliseconds: 200));
    await settle(tester, rounds: 5);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(sent('shell'), contains('a long message, half written'));
    expect(storage.containsKey('pref_draft_h-shell'), isFalse);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a message sent but not confirmed is kept too', (tester) async {
    final p = await proxy(tester);
    final host = Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw');
    await Store.saveHosts([host]);
    var sessions = await home(tester);
    final s = sessions.open(host);
    await until(tester, () => s.status == SessionStatus.connected);
    final field = await composeOpen(tester);
    await tester.runAsync(() => p.mode('freeze'));
    await settle(tester);
    await send(tester, field, 'into the void');
    await tester.enterText(field, 'the next one');
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() => p.mode('ok'));
    sessions = await startAgain(tester);
    expect(find.text('into the void\n\nthe next one'), findsOneWidget);
    await tester.pump(); // the note comes once the compose bar is there
    expect(find.textContaining('in case it did not arrive'), findsOneWidget, reason: 'it may have');
    await until(tester, () => sessions.current?.status == SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a message confirmed after leaving the app is forgotten at once', (tester) async {
    final p = await proxy(tester);
    final host = Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw');
    await Store.saveHosts([host]);
    final sessions = await home(tester);
    final s = sessions.open(host);
    await until(tester, () => s.status == SessionStatus.connected);
    final field = await composeOpen(tester);
    await tester.runAsync(() => p.mode('downhold'));
    await settle(tester);
    await send(tester, field, 'deploy it now');
    await goAway(tester);
    await tester.pump();
    expect((await Store.draft('h-px')).unsent, 'deploy it now');
    await tester.runAsync(() => p.mode('ok'));
    // Real time only: the phone may stop the app's timers any moment.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    await tester.pump();
    expect(storage.containsKey('pref_draft_h-px'), isFalse);
    await comeBack(tester);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a message put back while the app was away keeps its note until it was seen', (tester) async {
    final p = await proxy(tester);
    final host = Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw');
    await Store.saveHosts([host, hostFor('wide')]);
    var sessions = await home(tester);
    final s = sessions.open(host);
    await until(tester, () => s.status == SessionStatus.connected);
    var field = await composeOpen(tester);
    await tester.runAsync(() => p.mode('downhold'));
    await settle(tester);
    await send(tester, field, 'deploy it now');
    // Away, the connection drops, and then the system closes the app.
    await goAway(tester);
    await tester.runAsync(() => p.mode('stall'));
    p.drop();
    await settle(tester);
    expect(s.status, isNot(SessionStatus.connected));
    expect(tester.widget<TextField>(field).controller!.text, 'deploy it now');
    await closedBySystem(tester);
    // Another session is on screen: nothing is said yet, nor is it forgotten.
    storage['pref_open_sessions'] = '{"ids":["h-px","h-wide"],"current":"h-wide"}';
    await tester.runAsync(() => p.mode('ok'));
    for (var i = 0; i < 2; i++) {
      sessions = await home(tester);
      expect(sessions.length, 2);
      await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));
      expect(find.textContaining('in case it did not arrive'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      if (i == 0) {
        await goAway(tester);
        await closedBySystem(tester);
      }
    }
    sessions.forHost('h-px')!.show();
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('in case it did not arrive'), findsOneWidget);
    field = find.widgetWithText(TextField, 'Write a message…').hitTestable();
    expect(tester.widget<TextField>(field).controller!.text, 'deploy it now');
    // Said once.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect((await Store.draft('h-px')), (text: 'deploy it now', unsent: '', unsure: false));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a message put back in a session in the background, or with the app away, says so later', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    final field = await composeOpen(tester);
    await tester.runAsync(() => p.mode('stall'));
    await send(tester, field, 'first');
    final other = await openSession(tester, sessions, 'shell');
    p.drop();
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 5);
    expect(find.textContaining('in case it did not arrive'), findsNothing);
    await tester.runAsync(() => p.mode('ok'));
    s.show();
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('in case it did not arrive'), findsOneWidget);
    await overTime(tester, () => false, seconds: 8);
    await until(tester, () => s.status == SessionStatus.connected);
    expect(find.textContaining('in case it did not arrive'), findsNothing);

    await tester.runAsync(() => p.mode('stall'));
    await send(tester, field.hitTestable(), 'second');
    await goAway(tester);
    p.drop();
    await settle(tester);
    await tester.pump(const Duration(seconds: 10));
    await tester.runAsync(() => p.mode('ok'));
    await comeBack(tester);
    await tester.pump();
    expect(find.textContaining('in case it did not arrive'), findsOneWidget);
    await until(tester, () => s.status == SessionStatus.connected);
    other.close();
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('the note about a message put back is above it, and waits for Files to close', (tester) async {
    await Store.saveHosts([hostFor('shell')]);
    await Store.setDraft('h-shell', (text: '', unsent: 'deploy it now', unsure: false));
    storage['pref_open_sessions'] = '{"ids":["h-shell"],"current":"h-shell"}';
    var sessions = await home(tester);
    await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));
    await tester.pump(const Duration(seconds: 1));
    final note = find.textContaining('in case it did not arrive');
    final field = find.widgetWithText(TextField, 'Write a message…').hitTestable();
    expect(tester.widget<TextField>(field).controller!.text, 'deploy it now');
    expect(tester.getRect(note).bottom, lessThan(tester.getRect(field).top));
    await closeHome(tester, sessions);

    final p = await proxy(tester);
    sessions = await home(tester);
    final s = sessions.open(Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw'));
    await Store.saveHosts([s.host]);
    await until(tester, () => s.status == SessionStatus.connected);
    await composeOpen(tester);
    await tester.runAsync(() => p.mode('stall'));
    await send(tester, field, 'and this');
    stateOf(s).openFiles();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    p.drop();
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 5);
    await overTime(tester, () => false, seconds: 3);
    expect((await Store.draft('h-px')).unsure, isTrue, reason: 'not seen yet');
    await tester.runAsync(() => p.mode('ok'));
    Navigator.of(tester.element(find.byType(SftpScreen))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(note, findsOneWidget);
    await connected(tester, s);
    expect((await Store.draft('h-px')).unsure, isFalse);
    await closeHome(tester, sessions);
  }, skip: python == null);

  for (final (how, most) in [('refuse', 1), ('cut', 3)]) {
    testWidgets('a server that turns the login away ($how) is not asked again and again', (tester) async {
      final away = File('${dir.path}/away-$how'), given = <String>[];
      final port = await extraServer(tester, ['--turn-away', away.path], trust: true, given: given);
      final p = await proxy(tester, to: port);
      final host = Host(id: 'h-away', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw');
      await Store.saveHosts([host]);
      var sessions = await home(tester);
      var s = sessions.open(host);
      await until(tester, () => s.status == SessionStatus.connected);
      expect((given.length, await Store.failedLogins('h-away')), (1, null));
      given.clear();
      away.writeAsStringSync(how);
      p.drop();
      // It is tried by itself, and then left alone: with time, coming back
      // to the app, and starting it again.
      await overTime(tester, () => given.length >= most, seconds: 60);
      if (how == 'refuse') await answer(tester, 'Password', null);
      await until(tester, () => s.status == SessionStatus.closed);
      if (how == 'cut') expect(said(s), matches(RegExp(r'[^.]\. That happened 3 logins in a row, so the server may be turning you away\.')));
      await overTime(tester, () => false, seconds: 40);
      for (var i = 0; i < 3; i++) {
        await goAway(tester);
        await comeBack(tester);
        await overTime(tester, () => false, seconds: 5);
      }
      for (var i = 0; i < 2; i++) {
        sessions = await startAgain(tester);
        s = sessions.all.single;
        await until(tester, () => s.status == SessionStatus.closed);
        expect(said(s), contains('was not completed. Servers may ban who tries again and again'));
        await overTime(tester, () => false, seconds: 5);
      }
      expect((given.length, s.status), (most, SessionStatus.closed));
      // A refusal stands. What was cut off may have been the network: later,
      // coming back is worth one more try, and so is a start.
      addTearDown(() => TerminalScreenState.debugNow = DateTime.now);
      for (final hours in [2, 4]) {
        TerminalScreenState.debugNow = () => DateTime.now().add(Duration(hours: hours));
        if (hours == 4) {
          sessions = await startAgain(tester);
          s = sessions.all.single;
        }
        for (var i = 0; i < 3; i++) {
          await goAway(tester);
          await comeBack(tester);
          await overTime(tester, () => false, seconds: 20);
        }
        await until(tester, () => s.status == SessionStatus.closed);
        expect(given.length, how == 'cut' ? most + hours ~/ 2 : most);
      }
      // Asked to, it does; and once let in, all is as before.
      away.deleteSync();
      await tester.tap(find.byTooltip('Reconnect').hitTestable());
      await until(tester, () => s.status == SessionStatus.connected);
      expect((s.status, await Store.failedLogins('h-away')), (SessionStatus.connected, null));
      sessions = await startAgain(tester);
      await until(tester, () => sessions.all.single.status == SessionStatus.connected);
      expect(sessions.all.single.status, SessionStatus.connected);
      await closeHome(tester, sessions);
    }, skip: python == null);
  }

  testWidgets('a refused key is not sent again when the app starts', (tester) async {
    final port = await extraServer(tester, ['--auth', 'key'], trust: true);
    await Store.saveHosts([Host(id: 'h-key', hostname: '127.0.0.1', port: port, username: 'shell', auth: AuthMethod.key, privateKey: encryptedKey, passphrase: 'secret')]);
    var sessions = await home(tester);
    sessions.open((await Store.loadHosts()).single);
    await until(tester, () => sessions.all.single.status == SessionStatus.closed);
    expect(said(sessions.all.single), contains('did not accept the key'));
    sessions = await startAgain(tester);
    await until(tester, () => sessions.all.single.status == SessionStatus.closed);
    expect(said(sessions.all.single), allOf(contains('was not completed'), isNot(contains('Connecting to'))));
    // A host that is deleted leaves nothing behind.
    expect((await Store.failedLogins('h-key'))?.refused, isTrue);
    await Store.forget('h-key');
    expect(await Store.failedLogins('h-key'), isNull);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('nor is a password, when the app was closed while it asked for another', (tester) async {
    final away = File('${dir.path}/away-asking')..writeAsStringSync('refuse'), given = <String>[];
    final port = await extraServer(tester, ['--turn-away', away.path], trust: true, given: given);
    await Store.saveHosts([Host(id: 'h-away', hostname: '127.0.0.1', port: port, username: 'shell', password: 'pw')]);
    var sessions = await home(tester);
    sessions.open((await Store.loadHosts()).single);
    await until(tester, () => find.text('Password').evaluate().isNotEmpty);
    sessions = await startAgain(tester);
    await until(tester, () => sessions.all.single.status == SessionStatus.closed);
    expect(said(sessions.all.single), contains('was not completed'));
    expect(given, ['pw']);
    await closeHome(tester, sessions);
  }, skip: python == null);

  for (final (how, auth, key, sent) in [('password', 'asks', false, 1), ('key', 'code', true, 0)]) {
    testWidgets('nor when the server asks in its own words, after a $how', (tester) async {
      final given = <String>[];
      final port = await extraServer(tester, ['--auth', auth], trust: true, given: given);
      await Store.saveHosts([
        Host(id: 'h-own', hostname: '127.0.0.1', port: port, username: 'shell', password: 'no', auth: key ? AuthMethod.key : AuthMethod.password, privateKey: key ? encryptedKey : null, passphrase: key ? 'secret' : null),
      ]);
      var sessions = await home(tester);
      sessions.open((await Store.loadHosts()).single);
      await until(tester, () => find.byType(AlertDialog).evaluate().isNotEmpty);
      expect(find.byType(AlertDialog), findsOneWidget);
      sessions = await startAgain(tester);
      await until(tester, () => sessions.all.single.status == SessionStatus.closed);
      expect(said(sessions.all.single), contains('was not completed'));
      expect(given, hasLength(sent));
      await closeHome(tester, sessions);
    }, skip: python == null);
  }

  testWidgets('logins that get no answer are tried until the server is well', (tester) async {
    final away = File('${dir.path}/away-hang'), given = <String>[];
    final port = await extraServer(tester, ['--turn-away', away.path], trust: true, given: given);
    final p = await proxy(tester, to: port);
    await Store.saveHosts([Host(id: 'h-away', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw')]);
    final sessions = await home(tester);
    final s = sessions.open((await Store.loadHosts()).single);
    await until(tester, () => s.status == SessionStatus.connected);
    given.clear();
    away.writeAsStringSync('hang');
    p.drop();
    await overTime(tester, () => given.length >= 4, seconds: 240);
    expect(given, hasLength(4));
    expect(await Store.failedLogins('h-away'), isNull);
    away.deleteSync();
    await connected(tester, s, seconds: 90);
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a cut does not undo a refusal, nor count with those of long ago', (tester) async {
    final away = File('${dir.path}/away-both')..writeAsStringSync('cut'), given = <String>[];
    final port = await extraServer(tester, ['--turn-away', away.path], trust: true, given: given);
    await Store.saveHosts([Host(id: 'h-away', hostname: '127.0.0.1', port: port, username: 'shell', password: 'pw')]);
    await Store.noteCutLogins('h-away', 2, DateTime.now().subtract(const Duration(hours: 2)));
    var sessions = await home(tester);
    sessions.open((await Store.loadHosts()).single);
    sessions = await startAgain(tester);
    await until(tester, () => sessions.all.single.status == SessionStatus.closed);
    expect((await Store.failedLogins('h-away'))?.cuts, 1);
    await Store.noteRefusedLogin('h-away');
    sessions = await startAgain(tester);
    await until(tester, () => sessions.all.single.status == SessionStatus.closed);
    final before = given.length;
    await tester.tap(find.byTooltip('Reconnect').hitTestable());
    await until(tester, () => given.length > before && sessions.all.single.status == SessionStatus.closed);
    expect(given.length, before + 1);
    expect(said(sessions.all.single), isNot(contains('in a row')));
    expect((await Store.failedLogins('h-away'))?.refused, isTrue);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a host edited to log in in another way may be tried again', (tester) async {
    await Store.saveHosts([Host(id: 'h-edit', label: 'Mine', hostname: '127.0.0.1', port: port, username: 'nobody', password: 'pw')]);
    await Store.noteRefusedLogin('h-edit');
    final sessions = await home(tester);
    Future<void> change(String field, String to) async {
      await tester.longPress(find.textContaining('@127.0.0.1').hitTestable());
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, field), to);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    await change('Mine', 'My server');
    expect((await Store.failedLogins('h-edit'))?.refused, isTrue);
    await change('nobody', 'shell');
    expect(await Store.failedLogins('h-edit'), isNull);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('logins cut off are counted from one start of the app to the next', (tester) async {
    final away = File('${dir.path}/away-starts'), given = <String>[];
    final port = await extraServer(tester, ['--turn-away', away.path], trust: true, given: given);
    final host = Host(id: 'h-away', hostname: '127.0.0.1', port: port, username: 'shell', password: 'pw');
    await Store.saveHosts([host]);
    away.writeAsStringSync('cut');
    var sessions = await home(tester);
    sessions.open(host);
    for (var i = 1; i <= 5; i++) {
      await until(tester, () => sessions.all.single.status == SessionStatus.closed);
      expect(given.length, i.clamp(1, 3));
      sessions = await startAgain(tester);
    }
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a network that fails before the login is no refusal', (tester) async {
    final p = await proxy(tester);
    final sessions = await home(tester);
    await Store.saveHosts([Host(id: 'h-px', hostname: '127.0.0.1', port: p.port, username: 'shell', password: 'pw')]);
    final s = await throughProxy(tester, sessions, p.port);
    await tester.runAsync(() => p.mode('reset'));
    p.drop();
    final before = p.count();
    await overTime(tester, () => p.count() >= before + 4, seconds: 60);
    expect(p.count(), greaterThanOrEqualTo(before + 4));
    expect(await Store.failedLogins('h-px'), isNull);
    await tester.runAsync(() => p.mode('ok'));
    await connected(tester, s);
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a session disconnected by hand stays so; one the network dropped comes back', (tester) async {
    await Store.saveHosts([hostFor('shell'), hostFor('wide')]);
    var sessions = await home(tester);
    final a = await openSession(tester, sessions, 'shell');
    await openSession(tester, sessions, 'wide');
    stateOf(a).disconnect();
    await tester.pump();
    sessions = await startAgain(tester);
    expect([for (final s in sessions.all) s.host.id], ['h-wide']);
    await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('an app that ended right after opening its sessions again starts with the list', (tester) async {
    await Store.saveHosts([hostFor('shell')]);
    storage['pref_open_sessions'] = '{"ids":["h-shell"],"current":"h-shell"}';
    var sessions = await home(tester);
    expect(sessions.length, 1);
    await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));
    final crashed = Map.of(storage); // as it is on the phone at that moment
    await closeHome(tester, sessions);
    storage
      ..clear()
      ..addAll(crashed);
    sessions = await home(tester);
    expect(sessions.isEmpty, isTrue);
    expect(find.textContaining('were not opened again'), findsOneWidget);
    // Just the once.
    await openSession(tester, sessions, 'shell');
    await goAway(tester); // closed in the background: it did run
    await tester.pump();
    final later = Map.of(storage);
    await comeBack(tester);
    await closeHome(tester, sessions);
    storage
      ..clear()
      ..addAll(later);
    sessions = await home(tester);
    expect(sessions.length, 1);
    await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));
    await goAway(tester);
    await tester.pump();
    expect(storage.containsKey('pref_reopening'), isFalse, reason: 'left in good order');
    await comeBack(tester);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Keep screen on, turned on in a session opened again, stays on', (tester) async {
    await Store.saveHosts([hostFor('shell'), hostFor('wide')]);
    storage['pref_open_sessions'] = '{"ids":["h-shell"],"current":"h-shell"}';
    final sessions = await home(tester);
    await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));
    await tester.tap(find.byTooltip('More').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep screen on'), warnIfMissed: false); // its row takes it
    await tester.pumpAndSettle();
    sessions.close(sessions.all.single);
    await tester.pumpAndSettle();
    // The list opens it that way.
    await tester.tap(find.text('shell@127.0.0.1').first);
    await tester.pump();
    expect(sessions.current?.host.keepScreenOn, isTrue);
    await until(tester, () => sessions.all.every((s) => s.status == SessionStatus.connected));
    sessions.close(sessions.all.single);
    await tester.pumpAndSettle();
    // Another host is duplicated: the whole list is written again.
    await tester.tap(find.byTooltip('More').hitTestable().last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    final saved = await Store.loadHosts();
    expect(saved.length, 3);
    expect(saved.first.keepScreenOn, isTrue);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets("a quick connection's message is not kept, nor a deleted host's", (tester) async {
    final sessions = await home(tester);
    await openSession(tester, sessions, 'shell'); // not among the saved hosts
    final field = await composeOpen(tester);
    await tester.enterText(field, 'nowhere to come back to');
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(storage.keys.where((k) => k.contains('draft')), isEmpty);
    await closeHome(tester, sessions);

    await Store.saveHosts([hostFor('wide')]);
    await Store.setDraft('h-wide', (text: 'secret plans', unsent: '', unsure: false));
    expect(storage.keys, contains('pref_draft_h-wide'));
    storage['pref_font_h-wide'] = '12';
    final again = await home(tester);
    await tester.tap(find.byTooltip('More').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(storage.keys.where((k) => k.endsWith('h-wide')), isEmpty);
    await closeHome(tester, again);
  }, skip: python == null);

  // ------------------------------------------------------------ attachments

  Future<FakePicker> pick(WidgetTester tester, List<PlatformFile> files, {String what = 'Photo or screenshot'}) async {
    final picker = FakePicker(files);
    FilePickerPlatform.instance = picker;
    await tester.tap(find.byTooltip('Attach a picture or file').hitTestable());
    // (A progress ring never settles.)
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(what));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return picker;
  }

  Directory uploads() => Directory('${dir.path}/pocket-ssh-files');

  void noUploads() {
    if (uploads().existsSync()) uploads().deleteSync(recursive: true);
  }

  String message(WidgetTester tester) =>
      tester.widget<TextField>(find.widgetWithText(TextField, 'Write a message…')).controller!.text;

  testWidgets('a picture attached to a message is on the server, its path in the message', (tester) async {
    noUploads();
    final sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    final field = await composeOpen(tester);
    await tester.enterText(field, 'Look at this:');
    final picker = await pick(tester, [PickedFile('My shot (1).png', [1, 2, 3]), PickedFile('My shot (1).png', [4, 5])]);
    expect(picker.asked, FileType.image);
    await until(tester, () => message(tester).contains('-2.png'));
    expect(message(tester), 'Look at this: /pocket-ssh-files/My_shot_1_.png /pocket-ssh-files/My_shot_1_-2.png ');
    expect(File('${uploads().path}/My_shot_1_.png').readAsBytesSync(), [1, 2, 3]);
    expect(File('${uploads().path}/My_shot_1_-2.png').readAsBytesSync(), [4, 5]);
    expect(uploads().statSync().mode & 0x1ff, 0x1c0, reason: 'for the owner only (0700)');
    await tester.pump();
    expect(find.textContaining('Sending'), findsNothing);
    expect(picker.cleared, 1, reason: "the picker's copies are gone, once all were sent");
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a connection that drops during the upload: it goes on after the reconnection', (tester) async {
    noUploads();
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    final field = await composeOpen(tester);
    final file = PickedFile('data.csv', [7, 8, 9], stuck: true);
    final picker = await pick(tester, [file], what: 'File');
    expect(picker.asked, FileType.any);
    await settle(tester);
    expect(find.textContaining('Sending data.csv'), findsOneWidget);
    // Not without its file.
    await tester.enterText(field, 'Plot this');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(milliseconds: 200));
    expect(message(tester), 'Plot this');
    expect(find.textContaining('still on its way'), findsOneWidget);

    await tester.runAsync(() => p.mode('reset'));
    p.drop();
    await overTime(tester, () => find.textContaining('data.csv waits for the connection').evaluate().isNotEmpty, seconds: 5);
    expect(find.textContaining('data.csv waits for the connection'), findsOneWidget);
    await tester.runAsync(() => p.mode('ok'));
    await overTime(tester, () => message(tester).contains('data.csv'), seconds: 60);
    expect(message(tester), 'Plot this /pocket-ssh-files/data.csv ');
    expect(File('${uploads().path}/data.csv').readAsBytesSync(), [7, 8, 9]);
    expect(file.reads, 2);
    await settle(tester);
    expect([for (final f in uploads().listSync()) f.path.split('/').last], ['data.csv'], reason: 'no half a file left');
    expect(s.status, SessionStatus.connected);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a connection that keeps dropping during an upload ends it', (tester) async {
    noUploads();
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await composeOpen(tester);
    final file = PickedFile('big.bin', [7, 8, 9]);
    await tester.pump();
    for (var i = 0; i < Attachments.maxDrops; i++) {
      file.stuck = true;
      if (i == 0) await pick(tester, [file], what: 'File');
      await until(tester, () => file.reads == i + 1);
      expect(file.reads, i + 1, reason: 'sent again by itself');
      await settle(tester);
      file.stuck = true;
      p.drop();
      await overTime(tester, () => s.status != SessionStatus.connected, seconds: 5);
      await overTime(tester, () => s.status != SessionStatus.reconnecting, seconds: 5);
      await until(tester, () => s.status == SessionStatus.connected);
    }
    await settle(tester);
    expect(find.textContaining('the connection keeps dropping'), findsOneWidget);
    expect(file.reads, Attachments.maxDrops);
    // Closing the session leaves nothing of what was sent on the server.
    await tester.tap(find.byTooltip('Try again'));
    await until(tester, () => file.reads == Attachments.maxDrops + 1);
    await settle(tester);
    expect(uploads().listSync().length, 1, reason: 'the partial file; those from before are gone');
    sessions.closeAll();
    await until(tester, () => uploads().listSync().isEmpty);
    expect(uploads().listSync(), isEmpty);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('partial files of days before are removed, nothing else is', (tester) async {
    noUploads();
    uploads().createSync();
    final old = DateTime.now().subtract(const Duration(days: 2));
    for (final (name, time) in [
      ('.a.csv.abc123.pocket-ssh-part', old),
      ('.b.csv.abc123.pocket-ssh-part', DateTime.now()), // from another phone, now
      ('c.csv', old),
    ]) {
      File('${uploads().path}/$name')
        ..writeAsStringSync('x')
        ..setLastModifiedSync(time);
    }
    final sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    await composeOpen(tester);
    await pick(tester, [PickedFile('d.csv', [1])], what: 'File');
    await until(tester, () => message(tester).contains('d.csv'));
    await settle(tester);
    expect({for (final f in uploads().listSync()) f.path.split('/').last},
        {'.b.csv.abc123.pocket-ssh-part', 'c.csv', 'd.csv'});
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('back in the app with an upload on a dead connection, it is noticed soon', (tester) async {
    noUploads();
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await composeOpen(tester);
    await pick(tester, [PickedFile('data.csv', [7, 8, 9], stuck: true)], what: 'File');
    await settle(tester);
    // Alive: it goes on.
    await goAway(tester);
    await comeBack(tester);
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 20);
    expect(s.status, SessionStatus.connected);
    await goAway(tester);
    await tester.runAsync(() => p.mode('freeze'));
    await comeBack(tester);
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 18);
    expect(s.status, isNot(SessionStatus.connected));
    await tester.runAsync(() => p.mode('ok'));
    await overTime(tester, () => message(tester).contains('data.csv'), seconds: 60);
    expect(message(tester), '/pocket-ssh-files/data.csv ');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a file for a connection that is dead already: it is noticed, and the file goes on the next', (tester) async {
    noUploads();
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await composeOpen(tester);
    await tester.runAsync(() => p.mode('freeze'));
    await settle(tester);
    await pick(tester, [PickedFile('data.csv', [7, 8, 9])], what: 'File');
    await overTime(tester, () => find.textContaining('the server does not answer').evaluate().isNotEmpty, seconds: 25);
    expect(find.textContaining('the server does not answer'), findsOneWidget);
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 7);
    expect(s.status, isNot(SessionStatus.connected), reason: 'checked at once');
    await tester.runAsync(() => p.mode('ok'));
    await overTime(tester, () => message(tester).contains('data.csv'), seconds: 60);
    expect(message(tester), '/pocket-ssh-files/data.csv ');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('Send reconnects also while a file waits', (tester) async {
    noUploads();
    final sessions = await home(tester);
    final s = await openSession(tester, sessions, 'shell');
    final field = await composeOpen(tester);
    stateOf(s).disconnect();
    await tester.pump();
    await pick(tester, [PickedFile('a.txt', [1])], what: 'File');
    expect(find.textContaining('a.txt waits for the connection'), findsOneWidget);
    await tester.enterText(field, 'See');
    await tester.tap(find.byIcon(Icons.send));
    await until(tester, () => message(tester).contains('a.txt'));
    expect(message(tester), 'See /pocket-ssh-files/a.txt ');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('the copies of picked files stay while others are needed', (tester) async {
    noUploads();
    final left = FakePicker(const []);
    FilePickerPlatform.instance = left;
    final sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    await composeOpen(tester);
    expect(left.cleared, 1, reason: 'those left by an app that was closed');
    PickedCopies.hold(); // someone is picking, or uploading in Files
    final picker = await pick(tester, [PickedFile('a.txt', [1])], what: 'File');
    await until(tester, () => message(tester).contains('a.txt'));
    expect(picker.cleared, 0);
    PickedCopies.release();
    expect(picker.cleared, 1);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a connection that dies without a word during the upload is noticed', (tester) async {
    noUploads();
    final p = await proxy(tester);
    final sessions = await home(tester);
    final s = await throughProxy(tester, sessions, p.port);
    await composeOpen(tester);
    await pick(tester, [PickedFile('data.csv', [7, 8, 9], stuck: true)], what: 'File');
    await settle(tester);
    // Alive but slow to finish: the server answers, so it goes on.
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 90);
    expect(s.status, SessionStatus.connected, reason: 'the server still answers');
    await tester.runAsync(() => p.mode('freeze'));
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 40);
    expect(s.status, SessionStatus.connected, reason: 'patient during a transfer');
    await overTime(tester, () => s.status != SessionStatus.connected, seconds: 45);
    expect(s.status, isNot(SessionStatus.connected));
    await tester.runAsync(() => p.mode('ok'));
    await overTime(tester, () => message(tester).contains('data.csv'), seconds: 60);
    expect(message(tester), '/pocket-ssh-files/data.csv ');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('an upload can be given up, and one the server refuses tried again', (tester) async {
    noUploads();
    final sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    final field = await composeOpen(tester);
    await pick(tester, [PickedFile('a.txt', [1, 2], stuck: true), PickedFile('b.txt', [3])], what: 'File');
    await settle(tester);
    expect(find.textContaining('Sending a.txt (1 more to go)'), findsOneWidget);
    await tester.tap(find.byTooltip("Don't send the file"));
    await settle(tester);
    expect(find.textContaining('a.txt'), findsNothing);
    expect(message(tester), isEmpty);
    expect(uploads().listSync(), isEmpty, reason: 'no half a file left, nor the second');

    // A file is in the way of the folder.
    uploads().deleteSync();
    final block = File(uploads().path)..writeAsStringSync('x');
    await tester.enterText(field, 'See');
    await pick(tester, [PickedFile('c.txt', [1])], what: 'File');
    await until(tester, () => find.textContaining('Could not send c.txt').evaluate().isNotEmpty);
    expect(find.textContaining('Could not send c.txt'), findsOneWidget);
    block.deleteSync();
    await tester.tap(find.byTooltip('Try again'));
    await until(tester, () => message(tester).contains('c.txt'));
    expect(message(tester), 'See /pocket-ssh-files/c.txt ');
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('the path of a file goes ahead of the word being typed', (tester) async {
    noUploads();
    final sessions = await home(tester);
    await openSession(tester, sessions, 'shell');
    final field = await composeOpen(tester);
    await pick(tester, [PickedFile('a.txt', [1])], what: 'File');
    tester.widget<TextField>(field).controller!.value = const TextEditingValue(
      text: 'Compare with resul',
      selection: TextSelection.collapsed(offset: 18),
      composing: TextRange(start: 13, end: 18),
    );
    await until(tester, () => message(tester).contains('a.txt'));
    final v = tester.widget<TextField>(field).controller!.value;
    expect(v.text, 'Compare with /pocket-ssh-files/a.txt resul');
    expect(v.selection, TextSelection.collapsed(offset: v.text.length));
    expect(v.composing.textInside(v.text), 'resul');
    // Selected text stays as it was selected, with the path behind it.
    tester.widget<TextField>(field).controller!.value = const TextEditingValue(
      text: 'Compare',
      selection: TextSelection(baseOffset: 0, extentOffset: 7),
    );
    await pick(tester, [PickedFile('b.txt', [1])], what: 'File');
    await until(tester, () => message(tester).contains('b.txt'));
    final w = tester.widget<TextField>(field).controller!.value;
    expect(w.text, 'Compare /pocket-ssh-files/b.txt ');
    expect(w.selection.textInside(w.text), 'Compare');
    await closeHome(tester, sessions);
  }, skip: python == null);

  // ------------------------------------------------------------------- copy

  /// What the app puts on the clipboard from now on; asking it for what is
  /// there gives a secret.
  List<String> clipboard(WidgetTester tester) {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      if (call.method == 'Clipboard.getData') return {'text': 'my secret'};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    return copied;
  }

  /// The middle of a cell on screen.
  Offset cellAt(WidgetTester tester, int x, int y) {
    final render = tester.state<TerminalViewState>(find.byType(TerminalView).hitTestable()).renderTerminal;
    return render.localToGlobal(render.getOffset(CellOffset(x, y)) + render.cellSize.center(Offset.zero));
  }

  /// A long press at one cell, dragged on to another.
  Future<void> select(WidgetTester tester, (int, int) from, (int, int) to) async {
    final g = await tester.startGesture(cellAt(tester, from.$1, from.$2));
    await tester.pump(const Duration(milliseconds: 600));
    await g.moveTo(cellAt(tester, to.$1, to.$2));
    await tester.pump();
    expect(find.text('Copy'), findsNothing, reason: 'not under the finger');
    await g.up();
    await tester.pump();
  }

  final copy = find.widgetWithText(TextButton, 'Copy');

  testWidgets('selected text is copied with a button next to it', (tester) async {
    final copied = clipboard(tester);
    await Store.saveHosts([hostFor('mouse')]);
    final sessions = await home(tester);
    final s = await openSession(tester, sessions, 'mouse');
    final t = terminalOf(s);
    t.write('\x1b[2J\x1b[2;1Hfirst\x1b[1Cline here\x1b[3;1Hsecond line\x1b[30;1Hfar below');
    await tester.pump();
    final before = sent('mouse');

    await select(tester, (1, 1), (8, 2));
    expect(copied, isEmpty);
    expect(tester.getRect(copy).top, greaterThan(cellAt(tester, 0, 3).dy), reason: 'not over the text');
    await tester.tap(copy);
    await tester.pump();
    expect(copied, ['first line here\nsecond line']);
    expect(find.text('Copied: first line here second line'), findsOneWidget);
    await tester.pump();
    expect(copy, findsNothing);

    // Further down: the button is above it.
    await select(tester, (1, 29), (6, 29));
    expect(tester.getRect(copy).bottom, lessThan(cellAt(tester, 0, 20).dy));
    // The program draws over it: what was selected is copied all the same.
    t.write('\x1b[30;1Hall new!!');
    await tester.pump();
    expect(tester.widget<TouchTerminal>(terminal()).controller.selection, isNull, reason: 'no mark on other text');
    // Something elsewhere on the screen doesn't matter.
    t.write('\x1b[5;1Hspinner');
    await tester.pump();
    await tester.tap(copy);
    await tester.pump();
    expect(copied.last, 'far below');

    // The mark stays while the program draws elsewhere.
    await select(tester, (1, 1), (1, 1));
    t.write('\x1b[5;1Hspinner 2');
    await tester.pump();
    expect(tester.widget<TouchTerminal>(terminal()).controller.selection, isNotNull);
    // A tap beside puts it away, and is no click for the program.
    await tester.tapAt(cellAt(tester, 5, 15));
    await tester.pump(const Duration(milliseconds: 400));
    expect(copy, findsNothing);
    // Also once the mark is gone.
    await select(tester, (1, 1), (1, 1));
    t.write('\x1b[2;1Hxxxxxxx');
    await tester.pump();
    expect(copy, findsOneWidget);
    await tester.tapAt(cellAt(tester, 5, 15));
    await tester.pump(const Duration(milliseconds: 400));
    expect(copy, findsNothing);
    // And so does the cross. Nothing but blanks is nothing.
    await select(tester, (1, 2), (1, 2));
    await tester.tap(find.byTooltip('Deselect'));
    await tester.pump();
    expect(copy, findsNothing);
    for (final to in [(6, 20), (1, 20)]) {
      await select(tester, (1, 20), to);
      expect(copy, findsNothing);
    }
    // From one blank to another, past the ends of the rows.
    t.write('\x1b[2J\x1b[11;3Hone two\x1b[12;1Hthree');
    await tester.pump();
    await select(tester, (1, 10), (25, 11));
    expect(tester.state<TouchTerminalState>(terminal()).selected, ' one two\nthree');
    await tester.tap(find.byTooltip('Deselect'));
    await tester.pump();
    // On a blank, sliding a little: nothing, and the next tap is a click.
    await select(tester, (20, 20), (20, 20));
    expect(tester.widget<TouchTerminal>(terminal()).controller.selection, isNull);
    await tester.tapAt(cellAt(tester, 5, 15));
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    expect(sent('mouse').substring(before.length), '\x1b[<0;6;16M\x1b[<0;6;16m');
    await select(tester, (25, 11), (4, 10));
    expect(tester.state<TouchTerminalState>(terminal()).selected, 'one two\nthree');
    await tester.tap(find.byTooltip('Deselect'));
    await tester.pump();
    expect(copied.length, 2);
    await settle(tester);
    expect(sent('mouse').length, before.length + 20, reason: 'nothing else of this reached the program');

    // The menu's Copy does the same as the bar's, also for rows broken for
    // want of room, and if the keyboard opened in between.
    final inMenu = find.widgetWithText(PopupMenuItem<String>, 'Copy');
    for (final (screen, to, text) in [
      ('\x1b[2J\x1b[3;1Hsecond line', (1, 2), 'second'),
      ('\x1b[2J\x1b[3;1H  some words that go on in\x1b[4;1H  the next row', (12, 3), 'some words that go on in the next row'),
    ]) {
      for (final keyboard in [false, true]) {
        for (final menu in [false, true]) {
          t.write(screen);
          await tester.pump();
          await select(tester, (3, 2), to);
          // Something new elsewhere on the screen: the mark stays.
          t.write('\x1b[15;1Hworking');
          await tester.pump();
          await tester.pump();
          expect(tester.widget<TouchTerminal>(terminal()).controller.selection, isNotNull);
          if (keyboard) {
            tester.view.viewInsets = const FakeViewPadding(bottom: 600);
            await tester.pumpAndSettle();
          }
          copied.add('');
          if (menu) {
            await tester.tap(find.byTooltip('More').hitTestable());
            await tester.pumpAndSettle();
            await tester.tap(inMenu);
          } else {
            await tester.tap(copy);
          }
          await tester.pumpAndSettle();
          expect(copied.last, text, reason: 'keyboard $keyboard, menu $menu');
          expect(find.textContaining('Copied: '), findsOneWidget);
          expect(copy, findsNothing);
          expect(tester.widget<TouchTerminal>(terminal()).controller.selection, isNull);
          tester.view.viewInsets = FakeViewPadding.zero;
          await tester.pumpAndSettle();
        }
      }
    }
    expect(find.textContaining('as shown'), findsNothing);
    t.write('\x1b[2J\x1b[3;1Hsecond line');
    await tester.pump();

    // And a hardware keyboard, also once the mark is gone.
    await select(tester, (1, 2), (8, 2));
    t.write('\x1b[3;1Hxxxxxx');
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump();
    expect(copied.last, 'second line');
    expect(copy, findsNothing);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('text copied in zellij, tmux or vim is on the clipboard, for the session on screen only', (tester) async {
    final copied = clipboard(tester);
    await Store.saveHosts([hostFor('mouse'), hostFor('shell')]);
    final sessions = await home(tester);
    final s = await openSession(tester, sessions, 'mouse');
    final t = terminalOf(s);
    String osc(String text) => '\x1b]52;c;${base64.encode(utf8.encode(text))}\x1b\\';
    t.write(osc('from zellij'));
    await tester.pump();
    expect(copied, ['from zellij']);
    expect(find.text('Copied: from zellij'), findsOneWidget);

    // Nothing selected there, and a question for what is on the clipboard.
    final before = sent('mouse');
    t.write('\x1b]52;c;\x1b\\\x1b]52;c;?\x1b\\\x1b]52;c;?\x07');
    await settle(tester);
    expect(copied, ['from zellij']);
    expect(sent('mouse'), before, reason: 'the clipboard never leaves the phone');

    // The word that a double tap selected here as well.
    t.write('\x1b[2J\x1b[2;1Hsame other');
    await tester.pump();
    await select(tester, (1, 1), (1, 1));
    t.write(osc('same'));
    await tester.pump();
    expect(copy, findsNothing);
    await select(tester, (6, 1), (6, 1));
    t.write(osc('something else'));
    await tester.pump();
    expect(copy, findsOneWidget);
    expect(copied, ['from zellij', 'same', 'something else']);

    // Files covers it: it would go unseen.
    stateOf(s).openFiles();
    await settle(tester, rounds: 20);
    expect(find.byType(SftpScreen), findsOneWidget);
    t.write(osc('under Files'));
    await tester.pump();
    Navigator.of(tester.element(find.byType(SftpScreen))).pop();
    await settle(tester, rounds: 20);

    await openSession(tester, sessions, 'shell');
    t.write(osc('in the background'));
    await tester.pump();
    s.show();
    await tester.pump();
    await goAway(tester);
    t.write(osc('with the app away'));
    await comeBack(tester);
    expect(copied.length, 3);
    await closeHome(tester, sessions);
  }, skip: python == null);

  testWidgets('a double tap selects a word here, and clicks twice for zellij to do so', (tester) async {
    final copied = clipboard(tester);
    await open(tester, 'mouse');
    final t = tester.state<TerminalScreenState>(find.byType(TerminalScreen)).terminal;
    t.write('\x1b[2J\x1b[2;1Hupper\x1b[30;1Hlower word');
    await tester.pump();
    for (final (y, word) in [(29, 'lower'), (1, 'upper')]) {
      final before = sent('mouse').length;
      for (var i = 0; i < 2; i++) {
        await tester.tapAt(cellAt(tester, 2, y));
        await tester.pump(const Duration(milliseconds: 80));
      }
      await settle(tester);
      expect(sent('mouse').substring(before), '\x1b[<0;3;${y + 1}M\x1b[<0;3;${y + 1}m' * 2);
      expect((tester.getRect(copy).top - cellAt(tester, 2, y).dy).abs(), greaterThan(200), reason: 'not over it');
      await tester.tap(copy);
      await tester.pump();
      expect(copied.last, word);
      await tester.pump(const Duration(seconds: 1));
    }
    await close(tester);
  }, skip: python == null);

  testWidgets('the bar to copy fits a small screen with large letters', (tester) async {
    for (final scale in [1.0, 2.0, 3.0]) {
      await open(tester, 'mouse');
      tester.view.physicalSize = const Size(320, 640) * tester.view.devicePixelRatio;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      tester.takeException(); // the rest of the screen is not what this is about
      tester.state<TerminalScreenState>(find.byType(TerminalScreen)).terminal.write('\x1b[2J\x1b[2;1Hword');
      await tester.pump();
      await select(tester, (1, 1), (1, 1));
      expect(tester.takeException(), isNull);
      expect(tester.getRect(copy).left, greaterThanOrEqualTo(0));
      expect(tester.getRect(find.byTooltip('Deselect')).right, lessThanOrEqualTo(320));
      await close(tester);
    }
  }, skip: python == null);

  testWidgets('a text the phone cannot copy is said, and stays selected', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') throw PlatformException(code: 'TransactionTooLarge');
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await open(tester, 'mouse');
    tester.state<TerminalScreenState>(find.byType(TerminalScreen)).terminal.write('\x1b[2J\x1b[2;1Hword');
    await tester.pump();
    await select(tester, (1, 1), (1, 1));
    await tester.tap(copy);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('could not copy'), findsOneWidget);
    expect(copy, findsOneWidget);
    await close(tester);
  }, skip: python == null);

  // ------------------------------------------------------------------ links

  testWidgets('links in the terminal open in the browser, or are copied', (tester) async {
    final sessions = await home(tester);
    final s = await openSession(tester, sessions, 'shell');
    final launched = <String>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), (call) async {
      launched.add((call.arguments as Map)['url'] as String);
      return true;
    });
    String? clipboard;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    Future<void> menu() async {
      await tester.tap(find.byTooltip('More').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Links…'));
      await tester.pumpAndSettle();
    }

    await menu();
    expect(find.text('No web links in the terminal'), findsOneWidget);
    terminalOf(s).write('\r\nReport: https://example.org/report.html\r\n'
        '\x1b]8;;https://example.org/pull/7\x1b\\PR 7\x1b]8;;\x1b\\\r\n');
    await menu();
    await tester.tap(find.text('https://example.org/pull/7'));
    await tester.pumpAndSettle();
    expect(launched, ['https://example.org/pull/7']);
    await menu();
    await tester.tap(find.byTooltip('Copy link').first);
    await tester.pumpAndSettle();
    expect(clipboard, 'https://example.org/report.html');
    expect(launched.length, 1);
    await closeHome(tester, sessions);
  }, skip: python == null);
}
