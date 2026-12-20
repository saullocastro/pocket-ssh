import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_ssh/services/remote_files.dart';

/// Path helpers always run. The SFTP tests run against a local asyncssh
/// server when POCKET_SSH_TEST_PYTHON names a Python that has asyncssh
/// (CI sets it); otherwise they are skipped.
void main() {
  group('paths', () {
    test('join', () {
      expect(joinPath('/home/me', 'a.txt'), '/home/me/a.txt');
      expect(joinPath('/home/me/', 'a.txt'), '/home/me/a.txt');
      expect(joinPath('/', 'etc'), '/etc');
      expect(joinPath('/home/me', '/tmp/x'), '/tmp/x');
    });
    test('parent', () {
      expect(parentPath('/home/me'), '/home');
      expect(parentPath('/home'), '/');
      expect(parentPath('/'), '/');
      expect(parentPath('/home/me/'), '/home');
    });
    test('normalize', () {
      expect(normalizePath('/a/./b/../c//'), '/a/c');
      expect(normalizePath('/../..'), '/');
      expect(normalizePath('a/../../b'), '../b');
      expect(normalizePath(''), '.');
    });
    test('base name', () {
      expect(baseName('/home/me/x.txt'), 'x.txt');
      expect(baseName('/'), '/');
    });
    test('names', () {
      expect(checkName('ok.txt'), isNull);
      expect(checkName(''), isNotNull);
      expect(checkName('a/b'), isNotNull);
      expect(checkName('..'), isNotNull);
    });
    test('sizes', () {
      expect(formatSize(0), '0 B');
      expect(formatSize(1023), '1023 B');
      expect(formatSize(1536), '1.5 KB');
      expect(formatSize(50 * 1024 * 1024), '50 MB');
    });
    test('folders first, then by name', () {
      RemoteEntry e(String n, bool d) => RemoteEntry(name: n, path: '/$n', isDirectory: d);
      final list = [e('b.txt', false), e('Zeta', true), e('a.txt', false), e('alpha', true)]..sort(compareEntries);
      expect(list.map((x) => x.name), ['alpha', 'Zeta', 'a.txt', 'b.txt']);
    });
  });

  final python = Platform.environment['POCKET_SSH_TEST_PYTHON'];
  group('SFTP against a local server', () {
    late Directory root;
    late Process server;
    late SSHClient client;
    late RemoteFiles files;
    late int port;

    Future<SSHClient> connect({void Function(SSHSocket)? socket}) async {
      final s = await SSHSocket.connect('127.0.0.1', port);
      socket?.call(s);
      final c = SSHClient(
        s,
        username: 'test',
        onPasswordRequest: () => 'pw',
        onVerifyHostKeyBlob: (_, __, ___) => true,
      );
      await c.authenticated;
      return c;
    }

    /// Whether a temporary upload file for [name] is in [dir]. (Tests that
    /// cut the connection leave theirs behind, as the server can't be told.)
    Future<bool> hasPartFiles(RemoteFiles files, String dir, String name) async =>
        (await files.list(dir, showHidden: true))
            .any((e) => e.name.startsWith('.$name.') && e.name.endsWith(RemoteFiles.partSuffix));

    Future<void> waitFor(Future<bool> Function() ok) async {
      for (var i = 0; i < 50; i++) {
        if (await ok()) return;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('timed out waiting');
    }

    setUpAll(() async {
      root = await Directory.systemTemp.createTemp('pocket_ssh_sftp');
      await Directory('${root.path}/docs').create();
      await File('${root.path}/docs/hello.txt').writeAsString('hello\n');
      await File('${root.path}/.hidden').writeAsString('x');
      server = await Process.start(python!, ['test/fixtures/sftp_server.py', root.path]);
      final portFound = Completer<int>();
      server.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        if (line.startsWith('PORT ') && !portFound.isCompleted) portFound.complete(int.parse(line.substring(5)));
      });
      server.stderr.transform(utf8.decoder).listen(stderr.write);
      port = await portFound.future.timeout(const Duration(seconds: 20));
      client = await connect();
      files = await RemoteFiles.open(client);
    });

    tearDownAll(() async {
      files.close();
      client.close();
      server.kill();
      await root.delete(recursive: true);
    });

    test('home, list, hidden files', () async {
      expect(await files.home(), '/');
      final names = (await files.list('/')).map((e) => e.name).toList();
      expect(names, ['docs']);
      final all = (await files.list('/', showHidden: true)).map((e) => e.name).toList();
      expect(all, ['docs', '.hidden']);
      final docs = await files.list('/docs');
      expect(docs.single.name, 'hello.txt');
      expect(docs.single.size, 6);
      expect(docs.single.modified, isNotNull);
    });

    test('upload, download, progress', () async {
      final data = Uint8List.fromList(List.generate(3 * 1024 * 1024 + 7, (i) => i % 251));
      final up = Transfer(name: 'big.bin', upload: true, total: data.length);
      await files.upload(Stream.value(data), '/docs/big.bin', up);
      expect(up.done, data.length);
      expect(await File('${root.path}/docs/big.bin').readAsBytes(), data);

      final down = Transfer(name: 'big.bin', upload: false, total: data.length);
      final builder = BytesBuilder();
      await for (final chunk in files.download('/docs/big.bin', down)) {
        builder.add(chunk);
      }
      expect(builder.takeBytes(), data);
      expect(down.done, data.length);
    });

    test('upload refuses to replace unless asked', () async {
      final t = Transfer(name: 'hello.txt', upload: true);
      await expectLater(
        files.upload(Stream.value(Uint8List.fromList([1, 2])), '/docs/hello.txt', t),
        throwsA(isA<RemoteFileExists>()),
      );
      expect(await File('${root.path}/docs/hello.txt').readAsString(), 'hello\n');
      await files.upload(Stream.value(Uint8List.fromList(utf8.encode('new'))), '/docs/hello.txt',
          Transfer(name: 'hello.txt', upload: true), overwrite: true);
      expect(await File('${root.path}/docs/hello.txt').readAsString(), 'new');
    });

    test('a cancelled upload leaves no partial file', () async {
      final t = Transfer(name: 'slow.bin', upload: true);
      final chunks = StreamController<Uint8List>();
      final done = files.upload(chunks.stream, '/docs/slow.bin', t);
      chunks.add(Uint8List(1000));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      t.cancel();
      await expectLater(done, throwsA(isA<TransferCancelled>()));
      unawaited(chunks.close());
      expect(await files.exists('/docs/slow.bin'), isFalse);
      // The temporary file is removed in the background.
      await waitFor(() async => !await hasPartFiles(files, '/docs', 'slow.bin'));
    });

    test('a cancelled download stops with TransferCancelled', () async {
      await File('${root.path}/docs/c.bin').writeAsBytes(Uint8List(2 * 1024 * 1024));
      final t = Transfer(name: 'c.bin', upload: false);
      var got = 0;
      await expectLater(() async {
        await for (final chunk in files.download('/docs/c.bin', t)) {
          got += chunk.length;
          t.cancel();
        }
      }(), throwsA(isA<TransferCancelled>()));
      expect(got, lessThan(2 * 1024 * 1024));
    });

    test('a replace upload cut off by a dropped connection keeps the original', () async {
      await File('${root.path}/docs/input.csv').writeAsString('original data\n');
      late SSHSocket socket;
      final other = await connect(socket: (s) => socket = s);
      final otherFiles = await RemoteFiles.open(other);
      final chunks = StreamController<Uint8List>();
      final t = Transfer(name: 'input.csv', upload: true);
      final done = otherFiles.upload(chunks.stream, '/docs/input.csv', t, overwrite: true);
      chunks.add(Uint8List(256 * 1024));
      await waitFor(() async => t.done > 0);
      socket.destroy(); // the network goes away mid-upload
      await expectLater(done.timeout(const Duration(seconds: 10)), throwsA(isNot(isA<TimeoutException>())));
      unawaited(chunks.close());
      expect(await File('${root.path}/docs/input.csv').readAsString(), 'original data\n');
    });

    test('a finished replace upload swaps the file in', () async {
      await File('${root.path}/docs/swap.csv').writeAsString('v1');
      await files.upload(Stream.value(Uint8List.fromList(utf8.encode('v2'))), '/docs/swap.csv',
          Transfer(name: 'swap.csv', upload: true), overwrite: true);
      expect(await File('${root.path}/docs/swap.csv').readAsString(), 'v2');
      expect(await hasPartFiles(files, '/docs', 'swap.csv'), isFalse);
    });

    test('cancel works at once while the connection is stalled', () async {
      await File('${root.path}/docs/stall.bin').writeAsBytes(Uint8List(8 * 1024 * 1024));
      final other = await connect();
      final otherFiles = await RemoteFiles.open(other);
      Process.killPid(server.pid, ProcessSignal.sigstop); // server freezes
      addTearDown(() => Process.killPid(server.pid, ProcessSignal.sigcont));
      try {
        final down = Transfer(name: 'stall.bin', upload: false);
        final reading = otherFiles.download('/docs/stall.bin', down).drain<void>();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final sw = Stopwatch()..start();
        down.cancel();
        await expectLater(reading, throwsA(isA<TransferCancelled>()));
        expect(sw.elapsed, lessThan(const Duration(seconds: 2)));

        final chunks = StreamController<Uint8List>();
        final up = Transfer(name: 'u.bin', upload: true);
        final uploading = otherFiles.upload(chunks.stream, '/docs/u.bin', up);
        chunks.add(Uint8List(64 * 1024));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        sw.reset();
        up.cancel();
        await expectLater(uploading, throwsA(isA<TransferCancelled>()));
        expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
        unawaited(chunks.close());
      } finally {
        Process.killPid(server.pid, ProcessSignal.sigcont);
        // Let the server catch up first: closing a client with an SFTP
        // channel on a frozen server can raise an unhandled dartssh2 error.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        other.close();
      }
    });

    test('a replaced file keeps its permissions', () async {
      final script = File('${root.path}/docs/run.sh')..writeAsStringSync('echo 1\n');
      await Process.run('chmod', ['755', script.path]);
      await files.upload(Stream.value(Uint8List.fromList(utf8.encode('echo 2\n'))), '/docs/run.sh',
          Transfer(name: 'run.sh', upload: true), overwrite: true);
      expect(script.readAsStringSync(), 'echo 2\n');
      expect((script.statSync().mode & 0x1ff).toRadixString(8), '755');
    });

    test('replacing through a symlink keeps the link and updates its target', () async {
      final real = File('${root.path}/docs/real.cfg')..writeAsStringSync('old');
      final link = Link('${root.path}/docs/link.cfg')..createSync('real.cfg');
      await files.upload(Stream.value(Uint8List.fromList(utf8.encode('new'))), '/docs/link.cfg',
          Transfer(name: 'link.cfg', upload: true), overwrite: true);
      expect(FileSystemEntity.isLinkSync(link.path), isTrue);
      expect(real.readAsStringSync(), 'new');
      expect(await hasPartFiles(files, '/docs', 'real.cfg'), isFalse);
    });

    test('exists sees a broken link', () async {
      await Link('${root.path}/docs/dangling').create('${root.path}/nowhere');
      expect(await files.exists('/docs/dangling'), isTrue);
      final entry = (await files.list('/docs')).firstWhere((e) => e.name == 'dangling');
      expect(entry.isLink, isTrue);
      expect(entry.isDirectory, isFalse);
      await files.delete(entry);
    });

    test('mkdir, rename, delete', () async {
      await files.mkdir('/new');
      expect(await files.isDirectory('/new'), isTrue);
      await files.rename('/new', '/renamed');
      expect(await files.exists('/new'), isFalse);
      final entry = (await files.list('/')).firstWhere((e) => e.name == 'renamed');
      await files.delete(entry);
      expect(await files.exists('/renamed'), isFalse);
      final file = (await files.list('/docs')).firstWhere((e) => e.name == 'big.bin');
      await files.delete(file);
      expect(await files.exists('/docs/big.bin'), isFalse);
    });
  }, skip: python == null ? 'set POCKET_SSH_TEST_PYTHON to a Python with asyncssh' : false);

  group('SFTP on a slow server without posix-rename', () {
    late Directory root;
    late Process server;
    late SSHClient client;
    late RemoteFiles files;

    setUpAll(() async {
      root = await Directory.systemTemp.createTemp('pocket_ssh_plain');
      server = await Process.start(
          python!, ['test/fixtures/sftp_server.py', root.path, '--plain-rename', '--rename-delay', '1']);
      final portFound = Completer<int>();
      server.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        if (line.startsWith('PORT ') && !portFound.isCompleted) portFound.complete(int.parse(line.substring(5)));
      });
      server.stderr.transform(utf8.decoder).listen(stderr.write);
      client = SSHClient(
        await SSHSocket.connect('127.0.0.1', await portFound.future.timeout(const Duration(seconds: 20))),
        username: 'test',
        onPasswordRequest: () => 'pw',
        onVerifyHostKeyBlob: (_, __, ___) => true,
      );
      files = await RemoteFiles.open(client);
    });

    tearDownAll(() async {
      files.close();
      client.close();
      server.kill();
      await root.delete(recursive: true);
    });

    test('replace works without posix-rename', () async {
      File('${root.path}/a.txt').writeAsStringSync('old');
      await files.upload(Stream.value(Uint8List.fromList(utf8.encode('new'))), '/a.txt',
          Transfer(name: 'a.txt', upload: true), overwrite: true);
      expect(File('${root.path}/a.txt').readAsStringSync(), 'new');
    });

    test('Cancel while the file is being put in place loses nothing', () async {
      File('${root.path}/b.txt').writeAsStringSync('original');
      final t = Transfer(name: 'b.txt', upload: true);
      final done = files.upload(Stream.value(Uint8List.fromList(utf8.encode('replacement'))), '/b.txt', t,
          overwrite: true);
      for (var i = 0; i < 100 && !t.finishing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(t.finishing, isTrue);
      t.cancel(); // too late: ignored
      await done;
      expect(File('${root.path}/b.txt').readAsStringSync(), 'replacement');
      expect(root.listSync().map((e) => e.path).where((p) => p.endsWith(RemoteFiles.partSuffix)), isEmpty);
    });

    test('a server that stops answering while finishing ends the upload, and the swap still completes', () async {
      File('${root.path}/c.txt').writeAsStringSync('first');
      // The same connection, with a short wait for the final step (the server
      // takes about 2 s to rename here). Not closed: it shares [files]' SFTP.
      final impatient = RemoteFiles(files.sftp, finishTimeout: const Duration(milliseconds: 300));
      final t = Transfer(name: 'c.txt', upload: true);
      final watch = Stopwatch()..start();
      await expectLater(
        impatient.upload(Stream.value(Uint8List.fromList(utf8.encode('second'))), '/c.txt', t, overwrite: true),
        throwsA(isA<ServerNotAnswering>()),
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
      // When the server catches up, the file is in place and nothing is left over.
      bool swapped() =>
          File('${root.path}/c.txt').existsSync() &&
          File('${root.path}/c.txt').readAsStringSync() == 'second' &&
          !root.listSync().any((e) => e.path.endsWith(RemoteFiles.partSuffix));
      for (var i = 0; i < 100 && !swapped(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(swapped(), isTrue);
    });
  }, skip: python == null ? 'set POCKET_SSH_TEST_PYTHON to a Python with asyncssh' : false);
}
