import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_ssh/services/remote_files.dart';
import 'package:pocket_ssh/services/unreachable.dart';

void main() {
  test('says why a server cannot be reached, and no more than is known', () {
    String said(String message, [String? os, int code = 0]) =>
        unreachable(SocketException(message, osError: os == null ? null : OSError(os, code)), 'Lab', 'lab.example.org', 2222);
    // As Dart and the system put them, on Linux, Android and iPhone.
    for (final text in [
      said('Connection timed out, host: lab.example.org, port: 2222'),
      said('Connection timed out', 'Connection timed out', 110),
      said('Connection failed', 'Operation timed out', 60),
    ]) {
      expect(text, startsWith('Lab does not answer. It may be off, or out of reach from this network'));
      expect(text, isNot(contains('host:')));
    }
    expect(said("Failed host lookup: 'lab.example.org'", 'No address associated with hostname', 7),
        startsWith('The address lab.example.org was not found. Check its spelling'));
    expect(said('Connection refused', 'Connection refused', 111), allOf(startsWith('Lab refused the connection.'), contains('port 2222')));
    for (final os in ['Network is unreachable', 'Network is down']) {
      expect(said('Connection failed', os, 101), startsWith('There is no way to Lab from this phone now.'));
    }
    for (final os in ['No route to host', 'Host is down', 'Host is unreachable']) {
      expect(said('Connection failed', os, 113), startsWith('Lab does not respond. It may be off or asleep'));
    }
    expect(said('Connection failed', 'Permission denied', 13), 'Could not reach Lab (Permission denied).');
    expect(said('Something else'), 'Could not reach Lab (Something else).');
  });

  test('file transfer names what went wrong with the connection, without class names', () {
    expect(connectionTrouble(const ServerNotAnswering()), 'the server stopped answering');
    expect(connectionTrouble(SSHChannelRequestError('Failed to start sftp')), contains('no file transfer'));
    expect(connectionTrouble(SSHChannelOpenError(1, 'no more sessions')), contains('refused another channel'));
    for (final e in [const ConnectionLost(), SSHStateError('Connection closed'), SSHSocketError('x'), const SocketException('Broken pipe')]) {
      expect(connectionTrouble(e), 'the connection was lost');
    }
    expect(connectionTrouble(TimeoutException('x')), isNull);
    expect(connectionTrouble(const FileSystemException('No space left')), isNull);
  });
}
