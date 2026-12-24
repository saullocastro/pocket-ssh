import 'dart:async';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'remote_files.dart';

/// The folder in the login folder that attached files go to.
const attachmentsFolder = 'pocket-ssh-files';

/// The name a file called [name] on the phone gets on the server: one that
/// reads as a single word in a message, and in a shell without quotes.
String attachmentName(String name) {
  var n = name.replaceAll(RegExp(r'[^\p{L}\p{N}._-]+', unicode: true), '_');
  n = n.replaceFirst(RegExp(r'^[._-]+'), '');
  if (n.isEmpty) n = 'file';
  final (stem, extension) = _split(n);
  // Servers take names of 255 bytes, and a letter can be four.
  var bytes = 0;
  final kept = stem.runes.takeWhile((r) => (bytes += utf8.encode(String.fromCharCode(r)).length) <= 150);
  return '${String.fromCharCodes(kept)}$extension';
}

/// The [n]th name to try when [name] is taken: `plot.png`, `plot-2.png`…
String numberedName(String name, int n) {
  if (n < 2) return name;
  final (stem, extension) = _split(name);
  return '$stem-$n$extension';
}

(String, String) _split(String name) {
  final dot = name.lastIndexOf('.');
  // A long "extension" is part of the name.
  return dot <= 0 || name.length - dot > 12 ? (name, '') : (name.substring(0, dot), name.substring(dot));
}

/// The file picker's copies of picked files, in the app's cache. It can only
/// remove all of them, so that waits until none is needed: each one who
/// picks, or still has to send a picked file, [hold]s them meanwhile.
class PickedCopies {
  static int _holds = 0;

  static void hold([int n = 1]) => _holds += n;

  static void release([int n = 1]) {
    _holds -= n;
    clear();
  }

  /// Removes them, unless they are needed.
  static void clear() {
    if (_holds == 0) FilePicker.clearTemporaryFiles().catchError((Object _) {});
  }
}

/// The files picked for a message, on their way to the server one by one.
/// When one is there, [onUploaded] gets its path. A connection that drops
/// meanwhile leaves the file waiting: [connected] goes on with it.
class Attachments extends ChangeNotifier {
  Attachments({required this.client, required this.onUploaded, this.onStart, this.onEnd, this.onSuspect});

  /// The connection, or null while there is none.
  final SSHClient? Function() client;
  final void Function(String path) onUploaded;

  /// Around each transfer.
  final VoidCallback? onStart;
  final VoidCallback? onEnd;

  /// The server doesn't answer: the connection may be dead.
  final VoidCallback? onSuspect;

  final _waiting = <PlatformFile>[];
  Transfer? _transfer;
  String? _error;
  bool _noAnswer = false; // [_error] is that the server doesn't answer
  int _drops = 0; // connections that dropped during the file being sent
  bool _running = false;
  bool _disposed = false;

  /// A file whose upload is cut this often is not tried again by itself.
  static const maxDrops = 5;

  /// Partial files that dropped connections left on the server.
  final _left = <String>[];
  bool _swept = false;
  Future<void> _ran = Future.value();
  Future<void> _closing = Future.value();

  /// Completes once a cancelled upload has ended, and what it left on the
  /// server is cleaned up.
  Future<void> tidied() async {
    await _ran;
    await _closing;
  }

  bool get isEmpty => _waiting.isEmpty;
  int get length => _waiting.length;

  /// The name of the file on its way, or next.
  String get name => _waiting.isEmpty ? '' : _waiting.first.name;
  Transfer? get transfer => _transfer;

  /// Why the file could not be sent; null while it is sent or waits for the
  /// connection.
  String? get error => _error;

  void add(List<PlatformFile> files) {
    if (files.isEmpty || _disposed) return;
    _waiting.addAll(files);
    PickedCopies.hold(files.length);
    notifyListeners();
    if (_error == null) _start();
  }

  /// There is a connection (again).
  void connected() {
    // It was the connection, then.
    if (_noAnswer) _error = null;
    if (_error == null) _start();
  }

  /// After an [error].
  void retry() {
    _error = null;
    _drops = 0;
    notifyListeners();
    _start();
  }

  /// Gives up the file on its way and those after it.
  void cancel() {
    _error = null;
    _drops = 0;
    _drop(_waiting.length);
    _transfer?.cancel();
    if (!_disposed) notifyListeners();
  }

  void _drop(int n) {
    if (n == 0) return;
    _waiting.removeRange(0, n);
    PickedCopies.release(n);
  }

  void _start() {
    if (_running || _disposed) return;
    _running = true;
    _ran = _run();
  }

  Future<void> _run() async {
    try {
      while (_waiting.isNotEmpty && !_disposed) {
        final ssh = client();
        if (ssh == null) return; // [connected] goes on
        final file = _waiting.first;
        int? size;
        try {
          size = file.lengthSync() ?? await file.length();
        } catch (_) {} // then without a percentage
        if (_disposed || _waiting.isEmpty || !identical(_waiting.first, file)) continue; // cancelled
        final t = _transfer = Transfer(name: file.name, upload: true, total: size);
        _noAnswer = false;
        onStart?.call();
        notifyListeners();
        try {
          final path = await _upload(ssh, file, t);
          // Cancelled in the last moment: there, but not wanted any more.
          if (_disposed || _waiting.isEmpty || !identical(_waiting.first, file)) continue;
          _drop(1);
          _drops = 0;
          onUploaded(path);
        } catch (e) {
          // The end of the file's channel can come just before that of the
          // connection.
          if (_disposed || _waiting.isEmpty || !identical(_waiting.first, file)) continue; // cancelled
          final partial = t.partial;
          if (partial != null) _left.add(partial);
          if (e is! SftpStatusError && !ssh.isClosed) await Future<void>.delayed(const Duration(milliseconds: 300));
          if (_disposed || _waiting.isEmpty || !identical(_waiting.first, file)) continue; // cancelled
          final now = client();
          if (ssh.isClosed || !identical(now, ssh)) {
            // The connection went away: again on the next one.
            if (++_drops >= maxDrops) {
              _error = 'the connection keeps dropping';
            } else if (now != null && !identical(now, ssh)) {
              continue;
            }
            return;
          }
          _noAnswer = e is ServerNotAnswering || e is TimeoutException;
          _error = _describe(e);
          return;
        } finally {
          _transfer = null;
          onEnd?.call();
          if (!_disposed) notifyListeners();
          if (_noAnswer && _error != null && !_disposed) onSuspect?.call();
        }
      }
    } finally {
      _running = false;
    }
  }

  static const _answerTimeout = Duration(seconds: 20);

  Future<String> _upload(SSHClient ssh, PlatformFile file, Transfer t) async {
    final opening = RemoteFiles.open(ssh);
    final RemoteFiles files;
    try {
      files = await t.orCancelled(opening.timeout(_answerTimeout));
    } catch (_) {
      opening.then((f) => f.close(), onError: (Object _) {}); // in case it opens after all
      rethrow;
    }
    try {
      final folder = joinPath(await t.orCancelled(files.home().timeout(_answerTimeout)), attachmentsFolder);
      if (!await t.orCancelled(files.exists(folder).timeout(_answerTimeout))) {
        await t.orCancelled(files.mkdir(folder, private: true).timeout(_answerTimeout));
      }
      for (final path in _left.toList()) {
        await t.orCancelled(files.removePartial(path));
        _left.remove(path);
      }
      final name = attachmentName(file.name);
      for (var n = 1;; n++) {
        final path = joinPath(folder, numberedName(name, n));
        if (await t.orCancelled(files.exists(path).timeout(_answerTimeout))) continue;
        await files.upload(file.readAsByteStream(), path, t);
        if (!_swept) files.sweepPartials(folder);
        _swept = true;
        return path;
      }
    } finally {
      _closing = files.closeWhenTidy();
    }
  }

  static String _describe(Object e) => switch (e) {
        SftpStatusError() when e.code == SftpStatusCode.permissionDenied => 'the server does not allow it',
        SftpStatusError() => e.message.isEmpty ? 'the server refused it' : e.message,
        ServerNotAnswering() || TimeoutException() => 'the server does not answer',
        SSHChannelOpenError() || SSHChannelRequestError() => 'this server has no file transfer (SFTP)',
        _ => '$e',
      };

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}
