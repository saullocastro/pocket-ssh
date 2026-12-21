import 'package:material_ui/material_ui.dart';

/// The app icon's colours: a teal prompt on a navy pocket.
const brandTeal = Color(0xFF2BB5A0);
const brandNavy = Color(0xFF0F2A3A);

/// The terminal screen is always dark, whatever the phone's theme: its bars
/// take the icon's navy, so they stand apart from the black terminal.
abstract final class TerminalColors {
  static const bar = brandNavy;
  static const panel = Color(0xFF0B202D); // compose bar and keys row
  static const key = Color(0xFF1C3A4D);
  static const keyPressed = Color(0xFF2D5770);
  static const field = Color(0xFF17344A);
  static const accent = brandTeal;
  static const onAccent = Color(0xFF06241F);
  static const connecting = Color(0xFFFFC107);
  static const connected = brandTeal;
  static const disconnected = Color(0xFFFF6E6E);
}

ThemeData appTheme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: brandTeal, brightness: brightness),
      useMaterial3: true,
    );
