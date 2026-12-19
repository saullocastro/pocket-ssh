import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_ssh/models/host.dart';
import 'package:pocket_ssh/screens/terminal_screen.dart';
import 'package:pocket_ssh/services/keys.dart';

void main() {
  group('Host.parseQuick', () {
    test('user@host', () {
      final h = Host.parseQuick('pi@raspberrypi.local')!;
      expect(h.username, 'pi');
      expect(h.hostname, 'raspberrypi.local');
      expect(h.port, 22);
    });

    test('user@host:port', () {
      final h = Host.parseQuick('root@10.0.0.5:2222')!;
      expect(h.hostname, '10.0.0.5');
      expect(h.port, 2222);
    });

    test('IPv6 in brackets', () {
      final h = Host.parseQuick('me@[fe80::1]:2200')!;
      expect(h.hostname, 'fe80::1');
      expect(h.port, 2200);
    });

    test('rejects bad input', () {
      expect(Host.parseQuick('nohost'), isNull);
      expect(Host.parseQuick('@host'), isNull);
      expect(Host.parseQuick('u@host:99999'), isNull);
    });
  });

  test('Host JSON round trip', () {
    final h = Host(hostname: 'example.org', username: 'ana', port: 2022, auth: AuthMethod.key, privateKey: 'k');
    final back = Host.fromJson(h.toJson());
    expect(back.id, h.id);
    expect(back.port, 2022);
    expect(back.auth, AuthMethod.key);
    expect(back.startupCommand, '');
    expect(back.autoReconnect, isTrue);
    expect(back.keepScreenOn, isFalse);
    h.keepScreenOn = true;
    expect(Host.fromJson(h.toJson()).keepScreenOn, isTrue);
    expect(h.copy().keepScreenOn, isTrue);
  });

  test('older saved hosts without the new fields still load', () {
    final h = Host.fromJson({'id': '1', 'hostname': 'h', 'username': 'u'});
    expect(h.port, 22);
    expect(h.startupCommand, '');
    expect(h.autoReconnect, isTrue);
    expect(h.keepScreenOn, isFalse);
  });

  group('screenShouldStayOn', () {
    bool on({bool option = true, bool visible = true, bool open = true, bool retry = false}) =>
        screenShouldStayOn(option: option, visible: visible, sessionOpen: open, reconnectPending: retry);

    test('on while the session is open', () => expect(on(), isTrue));
    test('on while waiting to reconnect', () => expect(on(open: false, retry: true), isTrue));
    test('off when the option is off', () => expect(on(option: false), isFalse));
    test('off in the background', () => expect(on(visible: false), isFalse));
    test('off once the session has ended for good', () => expect(on(open: false), isFalse));
  });

  test('generated Ed25519 key reads back to the same public key', () {
    final key = generateEd25519(comment: 'test');
    expect(key.privatePem, contains('BEGIN OPENSSH PRIVATE KEY'));
    expect(key.publicLine, startsWith('ssh-ed25519 '));
    expect(publicLineFromPem(key.privatePem), key.publicLine);
  });
}
