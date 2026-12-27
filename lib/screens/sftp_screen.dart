import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../services/attachments.dart';
import '../services/remote_files.dart';
import '../services/store.dart';
import '../widgets/empty_state.dart';

/// Browse the server's files over SFTP, on the terminal's connection.
class SftpScreen extends StatefulWidget {
  const SftpScreen({
    super.key,
    required this.hostId,
    required this.hostTitle,
    required this.client,
    this.onTransferStart,
    this.onTransferEnd,
    this.onConnectionSuspect,
    this.answerTimeout = const Duration(seconds: 20),
  });

  final String hostId;
  final String hostTitle;

  /// The terminal's current SSH connection, or null while it is down.
  /// Asked again on Retry, so a reconnected terminal is picked up.
  final SSHClient? Function() client;

  /// Called when a transfer starts and ends, so the terminal can hold off
  /// its connection check meanwhile and then restore its own
  /// keep-screen-on state.
  final VoidCallback? onTransferStart;
  final VoidCallback? onTransferEnd;

  /// Called when the server stops answering or the connection seems lost,
  /// so the terminal can check it and reconnect: a connection that went
  /// silent may otherwise look alive for many minutes, and Retry would wait
  /// on it.
  final VoidCallback? onConnectionSuspect;

  /// How long opening the browser or listing a folder may wait for the
  /// server.
  final Duration answerTimeout;

  @override
  State<SftpScreen> createState() => _SftpScreenState();
}

enum _Conflict { replace, skip, cancel }

class _SftpScreenState extends State<SftpScreen> {
  RemoteFiles? _files;
  SSHClient? _openedOn; // the connection _files runs on
  String _path = '';
  List<RemoteEntry> _entries = [];
  bool _loading = true;
  String? _error;
  bool _showHidden = false;
  Transfer? _transfer;
  Future<void>? _running; // the transfer in progress, if any
  Timer? _progressTimer;

  String get _pathPref => 'sftp_path_${widget.hostId}';

  @override
  void initState() {
    super.initState();
    _cleanTemp();
    _open();
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _transfer?.cancel(); // ignored while a finished upload is put in place
    // Close SFTP only once the transfer has stopped, so an upload that is
    // being renamed into place isn't cut off half way.
    final files = _files;
    final running = _running;
    if (running == null) {
      files?.close();
    } else {
      running.whenComplete(() => files?.close());
    }
    super.dispose();
  }

  // ------------------------------------------------------------ connection

  Future<void> _open() async {
    if (_transfer != null) return; // reopening would cut the transfer
    setState(() {
      _loading = true;
      _error = null;
    });
    _files?.close();
    _files = null;
    final client = widget.client();
    if (client == null) {
      setState(() {
        _loading = false;
        _error = 'Not connected. Go back to the terminal, reconnect, then tap Retry.';
      });
      return;
    }
    try {
      final opening = RemoteFiles.open(client);
      final RemoteFiles files;
      try {
        files = await _answer(opening);
      } catch (_) {
        // If the server answers after all, don't leave SFTP open.
        unawaited(opening.then((f) => f.close(), onError: (Object _) {}));
        rethrow;
      }
      if (!mounted) return files.close();
      _files = files;
      _openedOn = client;
      _showHidden = await Store.pref('sftp_hidden') == 'true';
      final saved = await Store.pref(_pathPref);
      var start = await _answer(files.home());
      if (saved != null && saved.isNotEmpty) {
        try {
          if (await _answer(files.isDirectory(saved))) start = saved;
        } on TimeoutException {
          rethrow;
        } catch (_) {}
      }
      await _load(start);
    } catch (e) {
      if (!mounted) return;
      if (_isConnectionError(e)) widget.onConnectionSuspect?.call();
      setState(() {
        _loading = false;
        _error = 'Could not start file transfer: ${_describe(e)}';
      });
    }
  }

  Future<void> _load(String path) async {
    final files = _files;
    if (files == null || _checkConnection()) return;
    setState(() => _loading = true);
    try {
      final entries = await _answer(files.list(path, showHidden: _showHidden));
      if (!mounted) return;
      setState(() {
        _path = path;
        _entries = entries;
        _loading = false;
        _error = null;
      });
      Store.setPref(_pathPref, path);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _failed(e, 'Could not open $path');
    }
  }

  /// The terminal reconnected (or dropped) since this screen opened SFTP,
  /// so [_files] runs on a dead connection.
  bool get _stale => _files == null || !identical(widget.client(), _openedOn);

  /// Shows the Retry page if the connection is gone; returns true then.
  bool _checkConnection() {
    if (!_stale) return false;
    setState(() {
      _loading = false;
      _error = 'The connection was lost or replaced. Tap Retry to continue.';
    });
    return true;
  }

  /// Reports a failed operation: the Retry page for a lost connection,
  /// otherwise a message.
  void _failed(Object e, String what) {
    if (!mounted) return;
    if (_isConnectionError(e) || _stale) {
      if (!_stale && _transfer == null) widget.onConnectionSuspect?.call();
      setState(
        () => _error = switch (e) {
          TimeoutException() => 'No answer: ${_describe(e)}. Tap Retry to try again.',
          ServerNotAnswering() => 'The server stopped answering. Tap Retry to try again.',
          _ => 'The connection was lost. Tap Retry to continue.',
        },
      );
    } else {
      _snack('$what: ${_describe(e)}');
    }
  }

  Future<void> _refresh() => _load(_path);

  /// Waits for the server's answer, up to [SftpScreen.answerTimeout]. Not
  /// limited during a transfer: requests then queue behind the file's data,
  /// and on a slow link may take a while without anything being wrong.
  Future<T> _answer<T>(Future<T> step) => _transfer == null ? step.timeout(widget.answerTimeout) : step;

  bool _isConnectionError(Object e) =>
      e is ConnectionLost ||
      e is SftpAbortError ||
      e is SSHError ||
      e is StateError ||
      e is SocketException ||
      e is TimeoutException;

  String _describe(Object e) {
    if (e is SftpStatusError) {
      return switch (e.code) {
        SftpStatusCode.noSuchFile => 'not found',
        SftpStatusCode.permissionDenied => 'permission denied',
        _ => e.message.isEmpty ? 'error ${e.code}' : e.message,
      };
    }
    if (e is TransferCancelled) return 'cancelled';
    if (e is RemoteFileExists) return 'a file with that name exists';
    if (e is TimeoutException) return "the server didn't answer within ${widget.answerTimeout.inSeconds} s";
    return connectionTrouble(e) ?? '$e';
  }

  // --------------------------------------------------------------- helpers

  void _snack(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _copyPath(String path) async {
    await Clipboard.setData(ClipboardData(text: path));
    _snack('Copied $path');
  }

  Future<String?> _askName({required String title, String initial = '', required String action}) {
    final controller = TextEditingController(text: initial);
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void submit() {
            final e = checkName(controller.text);
            if (e != null) {
              setLocal(() => error = e);
            } else {
              Navigator.pop(ctx, controller.text);
            }
          }

          return AlertDialog(
            title: Text(title),
            content: TextField(
              controller: controller,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(errorText: error),
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(onPressed: submit, child: Text(action)),
            ],
          );
        },
      ),
    );
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  // ------------------------------------------------------------ operations

  Future<void> _newFolder() async {
    final name = await _askName(title: 'New folder', action: 'Create');
    if (name == null || _checkConnection()) return;
    try {
      await _files!.mkdir(joinPath(_path, name));
      await _refresh();
    } catch (e) {
      _failed(e, 'Could not create the folder');
    }
  }

  Future<void> _goTo() async {
    final controller = TextEditingController(text: _path);
    final target = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Go to folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(fontFamily: 'monospace'),
          decoration: const InputDecoration(hintText: '/home/me/results'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Go')),
        ],
      ),
    );
    if (target == null || target.trim().isEmpty || _checkConnection()) return;
    var path = target.trim();
    try {
      if (path == '~' || path.startsWith('~/')) {
        path = joinPath(await _files!.home(), path.substring(1).replaceFirst(RegExp('^/'), ''));
      } else if (!path.startsWith('/')) {
        path = joinPath(_path, path);
      }
    } catch (e) {
      _failed(e, 'Could not find the home folder');
      return;
    }
    await _load(normalizePath(path));
  }

  Future<void> _rename(RemoteEntry entry) async {
    final name = await _askName(title: 'Rename', initial: entry.name, action: 'Rename');
    if (name == null || name == entry.name) return;
    final target = joinPath(parentPath(entry.path), name);
    if (_checkConnection()) return;
    try {
      if (await _files!.exists(target)) {
        _snack('$name already exists');
        return;
      }
      await _files!.rename(entry.path, target);
      await _refresh();
    } catch (e) {
      _failed(e, 'Could not rename');
    }
  }

  Future<void> _delete(RemoteEntry entry) async {
    final what = entry.isDirectory ? 'folder' : 'file';
    if (!await _confirm('Delete $what?', '"${entry.name}" will be deleted from the server.', 'Delete')) return;
    if (_checkConnection()) return;
    try {
      await _files!.delete(entry);
      await _refresh();
    } catch (e) {
      if (entry.isDirectory && e is SftpStatusError) {
        _snack('Could not delete the folder. Only empty folders can be deleted here.');
      } else {
        _failed(e, 'Could not delete');
      }
    }
  }

  // ------------------------------------------------------------- transfers

  /// Runs one transfer with the progress bar shown and the screen kept on,
  /// so a long upload or download isn't stopped by the phone locking.
  Future<T?> _runTransfer<T>(Transfer t, Future<T> Function() body) async {
    setState(() => _transfer = t);
    _progressTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
    // The terminal behind it holds the screen on (it weighs every session);
    // on its own, the screen does.
    if (widget.onTransferStart != null) {
      widget.onTransferStart!();
    } else {
      WakelockPlus.enable().catchError((Object _) {});
    }
    final result = body();
    _running = result.then((_) {}, onError: (Object _) {});
    try {
      return await result;
    } finally {
      _running = null;
      _progressTimer?.cancel();
      _progressTimer = null;
      if (mounted) setState(() => _transfer = null);
      if (widget.onTransferEnd != null) {
        widget.onTransferEnd!();
      } else {
        WakelockPlus.disable().catchError((Object _) {});
      }
    }
  }

  Future<Directory> _tempDir() async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/sftp');
    await dir.create(recursive: true);
    return dir;
  }

  /// Downloads shared earlier are no longer needed.
  Future<void> _cleanTemp() async {
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/sftp');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  /// Android: save straight into a place the user picks. Elsewhere (iPhone),
  /// and for [share]: download into the app's cache, then open the share
  /// sheet, which has "Save to Files".
  Future<void> _download(RemoteEntry entry, {bool share = false, Rect? origin}) async {
    if (_transfer != null || _checkConnection()) return;
    final t = Transfer(name: entry.name, upload: false, total: entry.size);
    try {
      if (!share && Platform.isAndroid && FilePicker.supportsSaveFileFromStream) {
        final uri = await _runTransfer(
          t,
          () => FilePicker.saveFileFromStream(
            fileName: entry.name,
            data: _files!.download(entry.path, t),
            mimeType: 'application/octet-stream',
          ),
        );
        if (uri != null) _snack('Saved ${entry.name}');
        return;
      }
      final file = File('${(await _tempDir()).path}/${entry.name}');
      final sink = file.openWrite();
      try {
        await _runTransfer(t, () => sink.addStream(_files!.download(entry.path, t)));
      } finally {
        await sink.close();
      }
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], sharePositionOrigin: origin));
    } catch (e) {
      if (e is TransferCancelled) {
        _snack('Download cancelled');
      } else {
        _failed(e, 'Download failed');
      }
    }
  }

  Future<void> _upload() async {
    if (_transfer != null || _checkConnection()) return;
    PickedCopies.hold();
    try {
      final List<PlatformFile> picked;
      try {
        picked = await FilePicker.pickFiles();
      } catch (e) {
        _snack('Could not open the file picker: $e');
        return;
      }
      if (picked.isNotEmpty) await _uploadAll(picked);
    } finally {
      PickedCopies.release();
    }
  }

  Future<void> _uploadAll(List<PlatformFile> picked) async {
    final dir = _path;
    final uploaded = <String>[];
    try {
      for (final f in picked) {
        final remote = joinPath(dir, f.name);
        var overwrite = false;
        if (await _files!.exists(remote)) {
          final choice = await _askConflict(f.name);
          if (choice == _Conflict.cancel) break;
          if (choice == _Conflict.skip) continue;
          overwrite = true;
        }
        final t = Transfer(name: f.name, upload: true, total: f.lengthSync() ?? await f.length());
        await _runTransfer(t, () => _files!.upload(f.readAsByteStream(), remote, t, overwrite: overwrite));
        uploaded.add(remote);
      }
    } catch (e) {
      if (e is TransferCancelled) {
        _snack('Upload cancelled');
      } else {
        _failed(e, 'Upload failed');
      }
    }
    if (!mounted || _error != null) return;
    if (dir == _path) await _refresh();
    if (uploaded.length == 1) {
      _snack(
        'Uploaded to ${uploaded.single}',
        action: SnackBarAction(label: 'Copy path', onPressed: () => _copyPath(uploaded.single)),
      );
    } else if (uploaded.length > 1) {
      _snack('Uploaded ${uploaded.length} files to $dir');
    }
  }

  Future<_Conflict> _askConflict(String name) async {
    final choice = await showDialog<_Conflict>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('File exists'),
        content: Text('"$name" is already in this folder.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, _Conflict.cancel), child: const Text('Stop')),
          TextButton(onPressed: () => Navigator.pop(ctx, _Conflict.skip), child: const Text('Skip')),
          FilledButton(onPressed: () => Navigator.pop(ctx, _Conflict.replace), child: const Text('Replace')),
        ],
      ),
    );
    return choice ?? _Conflict.cancel;
  }

  // -------------------------------------------------------------------- UI

  Future<void> _entryActions(RemoteEntry entry, BuildContext tileContext) async {
    final box = tileContext.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    final isIos = Platform.isIOS;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true, // scrolls instead of cutting off in landscape
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(entry.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(_details(entry)),
            ),
            const Divider(height: 1),
            if (entry.isDirectory)
              _sheetItem(ctx, 'open', Icons.folder_open, 'Open')
            else ...[
              if (!isIos) _sheetItem(ctx, 'download', Icons.download, 'Download to phone'),
              _sheetItem(ctx, 'share', isIos ? Icons.ios_share : Icons.share, isIos ? 'Save or share…' : 'Share…'),
            ],
            _sheetItem(ctx, 'copy', Icons.content_copy, 'Copy path'),
            _sheetItem(ctx, 'rename', Icons.drive_file_rename_outline, 'Rename'),
            _sheetItem(ctx, 'delete', Icons.delete_outline, 'Delete'),
          ],
        ),
      ),
    );
    switch (action) {
      case 'open':
        await _load(entry.path);
      case 'download':
        await _download(entry);
      case 'share':
        await _download(entry, share: true, origin: origin);
      case 'copy':
        await _copyPath(entry.path);
      case 'rename':
        await _rename(entry);
      case 'delete':
        await _delete(entry);
    }
  }

  Widget _sheetItem(BuildContext ctx, String value, IconData icon, String label) =>
      ListTile(leading: Icon(icon), title: Text(label), onTap: () => Navigator.pop(ctx, value));

  static String _date(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  String _details(RemoteEntry e) {
    final parts = <String>[
      if (e.isDirectory) 'Folder' else if (e.size != null) formatSize(e.size!),
      if (e.modified != null) _date(e.modified!),
      if (e.isLink) 'link',
    ];
    return parts.join(' · ');
  }

  IconData _icon(RemoteEntry e) {
    if (e.isDirectory) return e.isLink ? Icons.folder_special_outlined : Icons.folder;
    final name = e.name.toLowerCase();
    if (RegExp(r'\.(png|jpe?g|gif|webp|svg|bmp|tiff?)$').hasMatch(name)) return Icons.image_outlined;
    if (RegExp(r'\.(pdf)$').hasMatch(name)) return Icons.picture_as_pdf_outlined;
    if (RegExp(r'\.(zip|tar|gz|tgz|bz2|xz|7z|zst)$').hasMatch(name)) return Icons.archive_outlined;
    if (RegExp(r'\.(txt|md|log|csv|json|ya?ml|toml|ini|cfg|py|sh|dart|c|h|cpp|rs|go|js|ts|tex)$').hasMatch(name)) {
      return Icons.description_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  Widget _transferBar(Transfer t) {
    final total = t.total;
    final progress = t.finishing
        ? 'Finishing…'
        : total == null
        ? formatSize(t.done)
        : '${formatSize(t.done)} of ${formatSize(total)}';
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(t.upload ? Icons.upload : Icons.download),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(value: t.finishing ? null : t.fraction),
                    const SizedBox(height: 2),
                    Text(progress, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              TextButton(onPressed: t.finishing ? null : t.cancel, child: const Text('Cancel')),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> _confirmLeave() async {
    final t = _transfer;
    if (t == null || t.finishing) return true;
    final ok = await _confirm('Stop the transfer?', '"${t.name}" is not finished yet.', 'Stop');
    if (ok) t.cancel();
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final atRoot = _path == '/';
    return PopScope(
      canPop: _transfer == null || _transfer!.finishing,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_path.isEmpty ? 'Files' : baseName(_path), overflow: TextOverflow.ellipsis),
              Text(
                _path.isEmpty ? widget.hostTitle : _path,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Up one folder',
              icon: const Icon(Icons.arrow_upward),
              onPressed: _files == null || atRoot || _path.isEmpty ? null : () => _load(parentPath(_path)),
            ),
            PopupMenuButton<String>(
              enabled: _files != null,
              onSelected: (v) async {
                switch (v) {
                  case 'new':
                    await _newFolder();
                  case 'goto':
                    await _goTo();
                  case 'home':
                    if (_checkConnection()) return;
                    try {
                      await _load(await _files!.home());
                    } catch (e) {
                      _failed(e, 'Could not find the home folder');
                    }
                  case 'hidden':
                    setState(() => _showHidden = !_showHidden);
                    Store.setPref('sftp_hidden', '$_showHidden');
                    await _refresh();
                  case 'copy':
                    await _copyPath(_path);
                  case 'refresh':
                    await _refresh();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'new', child: Text('New folder')),
                const PopupMenuItem(value: 'goto', child: Text('Go to folder…')),
                const PopupMenuItem(value: 'home', child: Text('Home folder')),
                const PopupMenuItem(value: 'copy', child: Text('Copy folder path')),
                CheckedPopupMenuItem(value: 'hidden', checked: _showHidden, child: const Text('Show hidden files')),
                const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
              ],
            ),
          ],
          bottom: _loading
              ? const PreferredSize(preferredSize: Size.fromHeight(4), child: LinearProgressIndicator())
              : null,
        ),
        floatingActionButton: _files == null || _transfer != null
            ? null
            : FloatingActionButton.extended(
                onPressed: _upload,
                icon: const Icon(Icons.upload),
                label: const Text('Upload'),
              ),
        bottomNavigationBar: _transfer == null ? null : _transferBar(_transfer!),
        body: _body(),
      ),
    );
  }

  Widget _body() {
    if (_error != null) {
      return EmptyState(
        icon: Icons.cloud_off,
        title: 'Files unavailable',
        message: _error,
        actions: [
          FilledButton.icon(
            onPressed: _transfer == null ? _open : null,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      );
    }
    if (_files == null) return const SizedBox.shrink();
    return RefreshIndicator(
      onRefresh: _refresh,
      child: _entries.isEmpty && !_loading
          ? LayoutBuilder(
              // Scrollable, so pulling down still refreshes.
              builder: (context, box) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: box.maxHeight,
                  child: EmptyState(
                    icon: Icons.folder_open,
                    title: 'This folder is empty',
                    message: _transfer == null ? 'Tap Upload to put a file from the phone here.' : null,
                  ),
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: _entries.length,
              itemBuilder: (_, i) {
                final e = _entries[i];
                return Builder(
                  builder: (tileContext) => ListTile(
                    leading: Icon(_icon(e), color: e.isDirectory ? Theme.of(context).colorScheme.primary : null),
                    title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(_details(e)),
                    onTap: () => e.isDirectory ? _load(e.path) : _entryActions(e, tileContext),
                    onLongPress: () => _entryActions(e, tileContext),
                    trailing: IconButton(
                      tooltip: 'More',
                      icon: const Icon(Icons.more_vert),
                      onPressed: () => _entryActions(e, tileContext),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
