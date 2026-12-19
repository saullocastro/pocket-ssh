import 'dart:async';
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
  bool _cancelled = false;
  final _cancel = Completer<void>();

  bool get cancelled => _cancelled;
  double? get fraction => (total == null || total == 0) ? null : (done / total!).clamp(0, 1).toDouble();

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _cancel.complete();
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
  RemoteFiles(this.sftp);

  final SftpClient sftp;

  static Future<RemoteFiles> open(SSHClient client) async => RemoteFiles(await client.sftp());

  void close() => sftp.close();

  /// The absolute path of the login folder.
  Future<String> home() async => normalizePath(await sftp.absolute('.'));

  Future<List<RemoteEntry>> list(String dir, {bool showHidden = false}) async {
    final names = await sftp.listdir(dir);
    final entries = <RemoteEntry>[];
    for (final n in names) {
      if (n.filename == '.' || n.filename == '..') continue;
      if (!showHidden && n.filename.startsWith('.')) continue;
      final path = joinPath(dir, n.filename);
      var attr = n.attr;
      final isLink = attr.isSymbolicLink;
      if (isLink) {
        // Show a link as what it points to, so a linked folder opens.
        try {
          attr = await sftp.stat(path);
        } catch (_) {}
      }
      entries.add(RemoteEntry(
        name: n.filename,
        path: path,
        isDirectory: attr.isDirectory,
        isLink: isLink,
        size: attr.isDirectory ? null : attr.size,
        modified: attr.modifyTime == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(attr.modifyTime! * 1000),
      ));
    }
    entries.sort(compareEntries);
    return entries;
  }

  Future<bool> exists(String path) async {
    try {
      await sftp.stat(path);
      return true;
    } on SftpStatusError catch (e) {
      if (e.code == SftpStatusCode.noSuchFile) return false;
      rethrow;
    }
  }

  Future<bool> isDirectory(String path) async => (await sftp.stat(path)).isDirectory;

  Future<void> mkdir(String path) => sftp.mkdir(path);

  Future<void> rename(String from, String to) => sftp.rename(from, to);

  /// Deletes a file, or an empty folder.
  Future<void> delete(RemoteEntry entry) =>
      entry.isDirectory && !entry.isLink ? sftp.rmdir(entry.path) : sftp.remove(entry.path);

  /// Streams the contents of a remote file, updating [transfer]. The stream
  /// ends with [TransferCancelled] if the transfer is cancelled.
  Stream<Uint8List> download(String path, Transfer transfer) async* {
    final file = await sftp.open(path);
    try {
      await for (final chunk in file.read(onProgress: (n) => transfer.done = n)) {
        if (transfer.cancelled) throw const TransferCancelled();
        yield chunk;
      }
      if (transfer.cancelled) throw const TransferCancelled();
    } finally {
      await file.close();
    }
  }

  /// Writes [data] to a new remote file at [path], updating [transfer].
  /// An existing file is replaced only when [overwrite] is set. A cancelled
  /// or failed upload removes the partly written file.
  Future<void> upload(
    Stream<Uint8List> data,
    String path,
    Transfer transfer, {
    bool overwrite = false,
  }) async {
    final mode = SftpFileOpenMode.write |
        SftpFileOpenMode.create |
        (overwrite ? SftpFileOpenMode.truncate : SftpFileOpenMode.exclusive);
    final file = await sftp.open(path, mode: mode);
    // Pass the data through a controller we can close: dartssh2 only stops
    // reading a source once it sends something, which a stalled source never
    // does, so cancelling closes the controller to end it.
    final source = StreamController<Uint8List>();
    final input = data.listen(source.add, onError: source.addError, onDone: source.close);
    source
      ..onPause = input.pause
      ..onResume = input.resume
      ..onCancel = input.cancel;
    var ok = false;
    try {
      final writer = file.write(source.stream, onProgress: (n) => transfer.done = n);
      await Future.any([writer.done, transfer._cancel.future]);
      if (transfer.cancelled) {
        await input.cancel();
        unawaited(source.close());
        await writer.abort().timeout(const Duration(seconds: 5), onTimeout: () {});
        throw const TransferCancelled();
      }
      await writer.done;
      ok = true;
    } finally {
      await file.close().catchError((Object _) {});
      if (!ok) {
        try {
          await sftp.remove(path);
        } catch (_) {}
      }
    }
  }
}
