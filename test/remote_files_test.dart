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

    setUpAll(() async {
      root = await Directory.systemTemp.createTemp('pocket_ssh_sftp');
      await Directory('${root.path}/docs').create();
      await File('${root.path}/docs/hello.txt').writeAsString('hello\n');
      await File('${root.path}/.hidden').writeAsString('x');
      server = await Process.start(python!, ['test/fixtures/sftp_server.py', root.path]);
      final port = Completer<int>();
      server.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        if (line.startsWith('PORT ') && !port.isCompleted) port.complete(int.parse(line.substring(5)));
      });
      server.stderr.transform(utf8.decoder).listen(stderr.write);
      client = SSHClient(
        await SSHSocket.connect('127.0.0.1', await port.future.timeout(const Duration(seconds: 20))),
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
        throwsA(isA<SftpStatusError>()),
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
}
