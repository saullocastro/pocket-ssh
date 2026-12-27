import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:math';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

/// One entry of a remote folder listing.
class RemoteEntry {
  RemoteEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.isLink = false,
    this.size,
    this.modified,
  });

  final String name;
  final String path;
  final bool isDirectory;
  final bool isLink;
  final int? size;
  final DateTime? modified;

  bool get isHidden => name.startsWith('.');
}

/// Thrown when a transfer was cancelled by the user.
class TransferCancelled implements Exception {
  const TransferCancelled();
  @override
  String toString() => 'Cancelled';
}

/// Progress and cancellation of one upload or download.
class Transfer {
  Transfer({required this.name, required this.upload, this.total});

  final String name;
  final bool upload;

  /// Size in bytes, when known.
  final int? total;
  int done = 0;

  /// The temporary file an upload is written to, once there is one.
  String? partial;

  /// The data is all sent and the file is being put in place; this step
  /// can't be cancelled.
  bool finishing = false;
  bool _cancelled = false;
  final _cancel = Completer<void>();

  bool get cancelled => _cancelled;
  double? get fraction => (total == null || total == 0) ? null : (done / total!).clamp(0, 1).toDouble();

  void cancel() {
    if (_cancelled || finishing) return;
    _cancelled = true;
    _cancel.complete();
  }

  /// Waits for [step] unless the transfer is cancelled first.
  Future<T> orCancelled<T>(Future<T> step) {
    step.ignore(); // its late error, if any, is not needed once cancelled
    return Future.any<T>([step, _cancel.future.then<T>((_) => throw const TransferCancelled())]);
  }
}

// ------------------------------------------------------------------ paths

/// Joins a folder and a name with `/` (remote paths are always POSIX).
String joinPath(String dir, String name) {
  if (name.startsWith('/')) return normalizePath(name);
  if (dir.isEmpty) return normalizePath(name);
  return normalizePath(dir.endsWith('/') ? '$dir$name' : '$dir/$name');
}

/// The parent folder of [path]; `/` stays `/`.
String parentPath(String path) {
  final p = normalizePath(path);
  if (p == '/') return '/';
  final i = p.lastIndexOf('/');
  if (i <= 0) return p.startsWith('/') ? '/' : '.';
  return p.substring(0, i);
}

/// The last part of [path].
String baseName(String path) {
  final p = normalizePath(path);
  if (p == '/') return '/';
  return p.substring(p.lastIndexOf('/') + 1);
}

/// Removes `.`, `..`, doubled and trailing slashes. Relative paths stay
/// relative.
String normalizePath(String path) {
  final absolute = path.startsWith('/');
  final parts = <String>[];
  for (final part in path.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty && parts.last != '..') {
        parts.removeLast();
      } else if (!absolute) {
        parts.add('..');
      }
      continue;
    }
    parts.add(part);
  }
  final joined = parts.join('/');
  if (absolute) return '/$joined';
  return joined.isEmpty ? '.' : joined;
}

/// Whether [name] can be used as a single file or folder name.
String? checkName(String name) {
  if (name.trim().isEmpty) return 'Enter a name';
  if (name.contains('/')) return 'A name can\'t contain /';
  if (name == '.' || name == '..') return 'Not allowed';
  return null;
}

/// Folders first, then by name (case-insensitive, then exact).
int compareEntries(RemoteEntry a, RemoteEntry b) {
  if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
  final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
  return c != 0 ? c : a.name.compareTo(b.name);
}

/// A size such as `0 B`, `12 KB`, `3.4 MB`.
String formatSize(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  if (unit == 0) return '$bytes B';
  return '${value < 10 ? value.toStringAsFixed(1) : value.round()} ${units[unit]}';
}

// ---------------------------------------------------------------- service

/// File operations over SFTP on an SSH connection that is already logged in.
class RemoteFiles {
  RemoteFiles(this.sftp, {this.finishTimeout = const Duration(seconds: 30)});

  final SftpClient sftp;

  /// How long an upload's last step (giving the file its name) may wait for
  /// the server. A connection that went silent, as when the phone moves
  /// from Wi-Fi to mobile data, may take many minutes to be noticed as lost.
  final Duration finishTimeout;
  final _closed = Completer<void>();

  /// Opens SFTP on a logged-in connection. When that connection ends,
  /// SFTP is closed too, so anything waiting on it fails at once instead of
  /// hanging.
  static Future<RemoteFiles> open(SSHClient client) async {
    final files = RemoteFiles(await client.sftp());
    unawaited(client.done.then((_) {}, onError: (Object _) {}).whenComplete(files.close));
    return files;
  }

  void close() {
    if (!_closed.isCompleted) _closed.complete();
    sftp.close();
  }

  /// What still runs after an operation ended: removing a partial file.
  Future<void> _tidying = Future.value();

  void _tidy(Future<void> step) {
    step.ignore();
    _tidying = Future.wait([_tidying, step]).then((_) {}, onError: (Object _) {});
  }

  /// Removes the partial file [path] an upload left behind, if it is there.
  Future<void> removePartial(String path) => _quietly(() => sftp.remove(path));

  /// Removes, in the background, partial files in [dir] from days before:
  /// uploads that ended with the app or the connection.
  void sweepPartials(String dir) => _tidy(() async {
        final yesterday = DateTime.now().subtract(const Duration(days: 1));
        for (final e in await list(dir, showHidden: true)) {
          final modified = e.modified;
          if (e.isDirectory || !e.name.endsWith(partSuffix) || modified == null || modified.isAfter(yesterday)) continue;
          await removePartial(e.path);
        }
      }());

  /// Closes once nothing is left to clean up on the server, or it takes too
  /// long.
  Future<void> closeWhenTidy() async {
    await _tidying.timeout(const Duration(seconds: 20), onTimeout: () {});
    close();
  }

  /// The absolute path of the login folder.
  Future<String> home() async => normalizePath(await sftp.absolute('.'));

  Future<List<RemoteEntry>> list(String dir, {bool showHidden = false}) async {
    final names = [
      for (final n in await sftp.listdir(dir))
        if (n.filename != '.' && n.filename != '..' && (showHidden || !n.filename.startsWith('.'))) n,
    ];
    // Show a link as what it points to, so a linked folder opens. The stats
    // are sent together (SFTP pipelines them), not one round trip each.
    final attrs = await Future.wait(names.map((n) async {
      if (!n.attr.isSymbolicLink) return n.attr;
      try {
        return await sftp.stat(joinPath(dir, n.filename));
      } catch (_) {
        return n.attr; // broken link
      }
    }));
    final entries = <RemoteEntry>[
      for (var i = 0; i < names.length; i++)
        RemoteEntry(
          name: names[i].filename,
          path: joinPath(dir, names[i].filename),
          isDirectory: attrs[i].isDirectory,
          isLink: names[i].attr.isSymbolicLink,
          size: attrs[i].isDirectory ? null : attrs[i].size,
          modified: attrs[i].modifyTime == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(attrs[i].modifyTime! * 1000),
        ),
    ];
    entries.sort(compareEntries);
    return entries;
  }

  /// Whether anything, even a broken link, has this name.
  Future<bool> exists(String path) async {
    try {
      await sftp.stat(path, followLink: false);
      return true;
    } on SftpStatusError catch (e) {
      if (e.code == SftpStatusCode.noSuchFile) return false;
      rethrow;
    }
  }

  Future<bool> isDirectory(String path) async => (await sftp.stat(path)).isDirectory;

  /// Makes a folder; a [private] one is for its owner only.
  Future<void> mkdir(String path, {bool private = false}) =>
      sftp.mkdir(path, private ? SftpFileAttrs(mode: const SftpFileMode.value(0x1c0)) : null); // 0700

  Future<void> rename(String from, String to) => sftp.rename(from, to);

  /// Deletes a file, or an empty folder.
  Future<void> delete(RemoteEntry entry) =>
      entry.isDirectory && !entry.isLink ? sftp.rmdir(entry.path) : sftp.remove(entry.path);

  /// How long cleanup (closing a file, removing a partial one) may take
  /// before it is given up, e.g. on a stalled connection.
  static const _cleanupTimeout = Duration(seconds: 5);

  Future<void> _quietly(Future<void> Function() step) async {
    try {
      await step().timeout(_cleanupTimeout);
    } catch (_) {}
  }

  /// Streams the contents of a remote file, updating [transfer]. Cancelling
  /// the transfer ends the stream with [TransferCancelled] at once, even if
  /// the connection has stalled.
  Stream<Uint8List> download(String path, Transfer transfer) {
    final out = StreamController<Uint8List>();
    SftpFile? file;
    StreamSubscription<Uint8List>? input;
    var finished = false;

    void finish([Object? error, StackTrace? stack]) {
      if (finished) return;
      finished = true;
      // Neither may wait: on a stalled connection they never complete.
      unawaited(input?.cancel());
      final f = file;
      if (f != null) unawaited(_quietly(f.close));
      if (error != null) out.addError(error, stack);
      unawaited(out.close());
    }

    out
      ..onPause = (() => input?.pause())
      ..onResume = (() => input?.resume())
      ..onCancel = (() => finish())
      ..onListen = () async {
        unawaited(transfer._cancel.future.then((_) => finish(const TransferCancelled())));
        unawaited(_closed.future.then((_) => finish(const ConnectionLost())));
        try {
          final f = await sftp.open(path);
          if (finished) {
            unawaited(_quietly(f.close));
            return;
          }
          file = f;
          input = f.read(onProgress: (n) => transfer.done = n).listen(
            (chunk) {
              if (!finished) out.add(chunk);
            },
            onError: finish,
            onDone: finish,
          );
        } catch (e, st) {
          finish(e, st);
        }
      };
    return out.stream;
  }

  static final _random = Random.secure();

  /// Marks the temporary files uploads are written under.
  static const partSuffix = '.pocket-ssh-part';

  /// A fresh temporary name for an upload, next to its target.
  static String partialPath(String path) {
    final tag = List.generate(6, (_) => _random.nextInt(36).toRadixString(36)).join();
    return joinPath(parentPath(path), '.${baseName(path)}.$tag$partSuffix');
  }

  Future<SftpFileAttrs?> _statOrNull(String path, {bool followLink = true}) async {
    try {
      return await sftp.stat(path, followLink: followLink);
    } on SftpStatusError catch (e) {
      if (e.code == SftpStatusCode.noSuchFile) return null;
      rethrow;
    }
  }

  /// Writes [data] to [path], updating [transfer]. An existing file is
  /// replaced only when [overwrite] is set; otherwise [RemoteFileExists].
  ///
  /// The data goes to a temporary name first and is renamed onto [path]
  /// only once it is complete, so a dropped connection or a cancel never
  /// leaves a half-written file under the real name, nor destroys the file
  /// being replaced. A replaced file keeps its permissions, and replacing
  /// through a symlink writes to the link's target and keeps the link.
  Future<void> upload(
    Stream<Uint8List> data,
    String path,
    Transfer transfer, {
    bool overwrite = false,
  }) async {
    var target = path;
    SftpFileAttrs? old;
    if (overwrite) {
      old = await _orStop<SftpFileAttrs?>(_statOrNull(path, followLink: false), transfer);
      if (old != null && old.isSymbolicLink) {
        // The server's realpath resolves the link.
        target = normalizePath(await _orStop(sftp.absolute(path), transfer));
        old = await _orStop<SftpFileAttrs?>(_statOrNull(target), transfer);
      }
    } else if (await _orStop(exists(path), transfer)) {
      throw RemoteFileExists(path);
    }

    final temp = transfer.partial = partialPath(target);
    final opening = sftp.open(
      temp,
      mode: SftpFileOpenMode.write | SftpFileOpenMode.create | SftpFileOpenMode.exclusive,
    );
    final SftpFile file;
    try {
      file = await _orStop(opening, transfer);
    } on SftpStatusError catch (e) {
      // A file we may write in a folder we may not: no room for a temporary
      // file, so write the file itself, as before 1.3.0.
      if (old != null && e.code == SftpStatusCode.permissionDenied) {
        return _uploadInPlace(data, target, transfer);
      }
      rethrow;
    } catch (_) {
      // If the server answers after all, close and remove what it opened.
      _tidy(opening.then((f) async {
        await _quietly(f.close);
        await _quietly(() => sftp.remove(temp));
      }, onError: (Object _) {}));
      rethrow;
    }

    var written = false;
    try {
      await _writeAll(file, data, transfer, cleanupOnCancel: () => sftp.remove(temp));
      written = true;
    } finally {
      if (!transfer.cancelled) {
        await _quietly(file.close);
        if (!written) await _quietly(() => sftp.remove(temp));
      }
    }

    // From here on the data is complete: finish the swap even if Cancel is
    // tapped (stopping half way through a non-atomic rename could lose both
    // files). Only a lost connection stops it.
    transfer.finishing = true;
    var keepTemp = false;
    final finishing = () async {
      final mode = old?.mode;
      if (mode != null) await _quietly(() => sftp.setStat(temp, SftpFileAttrs(mode: mode)));
      if (!overwrite && await exists(target)) throw RemoteFileExists(path);
      try {
        await sftp.rename(temp, target);
      } on SftpStatusError {
        // Servers without OpenSSH's posix-rename refuse an existing target:
        // remove the old file first. From then on the temporary file is the
        // only copy, so it is kept whatever happens.
        if (!overwrite || !await exists(target)) rethrow;
        keepTemp = true;
        await sftp.remove(target);
        await sftp.rename(temp, target);
      }
    }();
    // Remove the temporary file only once the steps above have failed, never
    // while they may still be running on the server.
    _tidy(finishing.then((_) {}, onError: (Object _) async {
      if (!keepTemp) await _quietly(() => sftp.remove(temp));
    }));
    // If the server stops answering, stop waiting but let the steps run on:
    // should it answer later, the swap still completes.
    await _orClosed(finishing.timeout(finishTimeout, onTimeout: () => throw const ServerNotAnswering()));
  }

  /// Overwrites [path] directly (only when no temporary file can be made).
  Future<void> _uploadInPlace(Stream<Uint8List> data, String path, Transfer transfer) async {
    final file = await _orStop(
      sftp.open(path, mode: SftpFileOpenMode.write | SftpFileOpenMode.truncate),
      transfer,
    );
    try {
      await _writeAll(file, data, transfer);
    } finally {
      if (!transfer.cancelled) await _quietly(file.close);
    }
  }

  /// Streams [data] into [file]. Ends at once with [TransferCancelled] or
  /// [ConnectionLost]; the slow part of stopping then runs in the
  /// background, followed by [cleanupOnCancel].
  Future<void> _writeAll(
    SftpFile file,
    Stream<Uint8List> data,
    Transfer transfer, {
    Future<void> Function()? cleanupOnCancel,
  }) async {
    // Pass the data through a controller we can close: dartssh2 only stops
    // reading a source once it sends something, which a stalled source never
    // does, so stopping closes the controller to end it.
    final source = StreamController<Uint8List>();
    final input = data.listen(source.add, onError: source.addError, onDone: source.close);
    source
      ..onPause = input.pause
      ..onResume = input.resume
      ..onCancel = input.cancel;
    final writer = file.write(source.stream, onProgress: (n) => transfer.done = n);
    await Future.any([writer.done, transfer._cancel.future, _closed.future]);
    if (_closed.isCompleted && !transfer.cancelled) {
      unawaited(input.cancel());
      unawaited(source.close());
      throw const ConnectionLost();
    }
    if (transfer.cancelled) {
      unawaited(input.cancel());
      unawaited(source.close());
      // Return at once; on a stalled connection this can take a while.
      _tidy(() async {
        await _quietly(writer.abort);
        await _quietly(file.close);
        if (cleanupOnCancel != null) await _quietly(cleanupOnCancel);
      }());
      throw const TransferCancelled();
    }
    await writer.done;
  }

  /// Waits for [step] unless the connection ends first.
  Future<T> _orClosed<T>(Future<T> step) {
    step.ignore();
    return Future.any<T>([step, _closed.future.then<T>((_) => throw const ConnectionLost())]);
  }

  /// Waits for [step], unless the transfer is cancelled or the connection
  /// ends first, so a stalled server can't hold up Cancel.
  Future<T> _orStop<T>(Future<T> step, Transfer transfer) {
    step.ignore(); // its late error, if any, is not needed once stopped
    return Future.any<T>([
      step,
      transfer._cancel.future.then<T>((_) => throw const TransferCancelled()),
      _closed.future.then<T>((_) => throw const ConnectionLost()),
    ]);
  }

}

/// What [e], met while transferring files, says about the connection; null if
/// it is about something else.
String? connectionTrouble(Object e) => switch (e) {
      ServerNotAnswering() => 'the server stopped answering',
      SSHChannelRequestError() => 'this server has no file transfer (SFTP)',
      SSHChannelOpenError() => 'the server refused another channel: it may allow too few at once, or only a terminal',
      ConnectionLost() || SftpAbortError() || SSHError() || SocketException() => 'the connection was lost',
      _ => null,
    };

/// The SSH connection ended during an operation.
class ConnectionLost implements Exception {
  const ConnectionLost();
  @override
  String toString() => 'The connection was lost';
}

/// The server stopped answering; the connection may be gone without SSH
/// having noticed yet.
class ServerNotAnswering extends ConnectionLost {
  const ServerNotAnswering();
  @override
  String toString() => 'The server stopped answering';
}

/// An upload would replace a file that the user didn't agree to replace.
class RemoteFileExists implements Exception {
  const RemoteFileExists(this.path);
  final String path;
  @override
  String toString() => '$path already exists';
}
