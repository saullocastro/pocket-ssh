// Pocket SSH: this file is not in upstream xterm.dart.

import 'dart:ui';

/// Draws the Powerline separators (U+E0B0 to U+E0BF): the arrows, half
/// circles and slants that zellij, tmux themes, shell prompts and vim's
/// status lines put between coloured segments.
///
/// They are private use characters, which only fonts patched for terminals
/// have: phones show a box for each. Drawn as shapes, they also fill the
/// cell exactly, so they join the segments beside them at any size.
abstract class Powerline {
  static bool draws(int charCode) => charCode >= 0xE0B0 && charCode <= 0xE0BF;

  /// How far a shape's straight side reaches into the cell beside it, whose
  /// colour it continues: cells don't start on whole pixels, and a line
  /// would show between the two.
  static const _overlap = 0.5;

  static void paint(Canvas canvas, Rect cell, int charCode, Color color) {
    assert(draws(charCode));
    final l = cell.left, t = cell.top, r = cell.right, b = cell.bottom;
    final middle = cell.center.dy;
    // Each solid shape is followed by its outline.
    final thin = charCode.isOdd;
    final paint = Paint()..color = color;

    if (!thin) {
      final path = Path();
      switch (charCode) {
        case 0xE0B0: // arrow to the right
          path.addPolygon([Offset(l - _overlap, t), Offset(l, t), Offset(r, middle), Offset(l, b), Offset(l - _overlap, b)], true);
        case 0xE0B2: // arrow to the left
          path.addPolygon([Offset(r + _overlap, t), Offset(r, t), Offset(l, middle), Offset(r, b), Offset(r + _overlap, b)], true);
        case 0xE0B4: // half circle to the right
          path
            ..moveTo(l - _overlap, t)
            ..lineTo(l, t)
            ..arcToPoint(Offset(l, b), radius: Radius.elliptical(cell.width, cell.height / 2))
            ..lineTo(l - _overlap, b)
            ..close();
        case 0xE0B6: // half circle to the left
          path
            ..moveTo(r + _overlap, t)
            ..lineTo(r, t)
            ..arcToPoint(Offset(r, b), radius: Radius.elliptical(cell.width, cell.height / 2), clockwise: false)
            ..lineTo(r + _overlap, b)
            ..close();
        case 0xE0B8: // lower left corner
          path.addPolygon([Offset(l - _overlap, t), Offset(l, t), Offset(r, b), Offset(l - _overlap, b)], true);
        case 0xE0BA: // lower right corner
          path.addPolygon([Offset(r + _overlap, t), Offset(r, t), Offset(l, b), Offset(r + _overlap, b)], true);
        case 0xE0BC: // upper left corner
          path.addPolygon([Offset(l - _overlap, t), Offset(r, t), Offset(l, b), Offset(l - _overlap, b)], true);
        case 0xE0BE: // upper right corner
          path.addPolygon([Offset(r + _overlap, t), Offset(l, t), Offset(r, b), Offset(r + _overlap, b)], true);
      }
      canvas.drawPath(path, paint);
      return;
    }

    final width = (cell.height / 16).clamp(1.0, 4.0);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    // The tips of the lines stay inside the cell.
    final path = Path();
    switch (charCode) {
      case 0xE0B1: // arrow to the right
        path.addPolygon([Offset(l, t), Offset(r - width / 2, middle), Offset(l, b)], false);
      case 0xE0B3: // arrow to the left
        path.addPolygon([Offset(r, t), Offset(l + width / 2, middle), Offset(r, b)], false);
      case 0xE0B5: // half circle to the right
        path
          ..moveTo(l, t + width / 2)
          ..arcToPoint(Offset(l, b - width / 2),
              radius: Radius.elliptical(cell.width - width / 2, (cell.height - width) / 2));
      case 0xE0B7: // half circle to the left
        path
          ..moveTo(r, t + width / 2)
          ..arcToPoint(Offset(r, b - width / 2),
              radius: Radius.elliptical(cell.width - width / 2, (cell.height - width) / 2), clockwise: false);
      case 0xE0B9 || 0xE0BF: // \
        path.addPolygon([Offset(l, t), Offset(r, b)], false);
      case 0xE0BB || 0xE0BD: // /
        path.addPolygon([Offset(r, t), Offset(l, b)], false);
    }
    canvas
      ..save()
      ..clipRect(cell)
      ..drawPath(path, paint)
      ..restore();
  }
}

/// Draws the medium triangles U+23F4 to U+23F7 (left, right, up, down), which
/// phone fonts don't have either. Claude Code marks its mode with two of them.
abstract class MediumTriangle {
  static bool draws(int charCode) => charCode >= 0x23F4 && charCode <= 0x23F7;

  static void paint(Canvas canvas, Rect cell, int charCode, Color color) {
    assert(draws(charCode));
    final c = cell.center;
    // Half its base, and half its height from there to the tip.
    final base = cell.width * .45, tip = cell.width * .4;
    final points = switch (charCode) {
      0x23F4 => [Offset(tip, -base), Offset(-tip, 0), Offset(tip, base)],
      0x23F5 => [Offset(-tip, -base), Offset(tip, 0), Offset(-tip, base)],
      0x23F6 => [Offset(-base, tip), Offset(0, -tip), Offset(base, tip)],
      _ => [Offset(-base, -tip), Offset(0, tip), Offset(base, -tip)],
    };
    canvas.drawPath(Path()..addPolygon([for (final p in points) c + p], true), Paint()..color = color);
  }
}
