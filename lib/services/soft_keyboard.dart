import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What Android tells of the on-screen keyboard. The other end is in
/// tool/setup_platforms.py; iPhones have none.
class SoftKeyboard {
  static const channel = MethodChannel('pocket_ssh/keyboard');

  /// Whether one is on the screen. A floating one, which phones like to use
  /// when held sideways, takes no room from the app: Flutter then can't tell
  /// that it closes. Always false on Android before 11.
  static ValueListenable<bool> get visible {
    _listen();
    return _visible;
  }

  /// Whether it is Gboard, Google's keyboard. False until Android has said.
  static ValueListenable<bool> get isGboard {
    _listen();
    return _isGboard;
  }

  static final _visible = ValueNotifier(false);
  static final _isGboard = ValueNotifier(false);
  static bool _listening = false;

  static void _listen() {
    if (_listening) return;
    _listening = true;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'visible') _visible.value = call.arguments == true;
      if (call.method == 'name') _named(call.arguments);
    });
    if (defaultTargetPlatform != TargetPlatform.android) return;
    channel.invokeMethod<String>('name').then(_named, onError: (_) {});
  }

  static void _named(Object? name) =>
      _isGboard.value = name is String && name.startsWith('com.google.android.inputmethod.latin/');
}
