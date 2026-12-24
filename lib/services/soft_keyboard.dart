import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Whether a keyboard is on the screen, as Android tells it. A floating one,
/// which phones like to use when held sideways, takes no room from the app:
/// Flutter then can't tell that it closes. The other end is in
/// tool/setup_platforms.py; iPhones and Android before 11 have none.
class SoftKeyboard {
  static const channel = MethodChannel('pocket_ssh/keyboard');

  static final ValueListenable<bool> visible = () {
    final visible = ValueNotifier(false);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'visible') visible.value = call.arguments == true;
    });
    return visible;
  }();
}
