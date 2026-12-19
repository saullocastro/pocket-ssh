import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_ssh/version.dart';

/// The version lives in pubspec.yaml; everything that repeats it must agree.
void main() {
  final pubspec = File('pubspec.yaml').readAsStringSync();
  final match = RegExp(r'''^version:\s*["']?([0-9]+\.[0-9]+\.[0-9]+)''', multiLine: true).firstMatch(pubspec);
  final version = match?.group(1) ?? '(no version in pubspec.yaml)';

  test('pubspec.yaml has a version X.Y.Z', () {
    expect(match, isNotNull);
  });

  test('About dialog shows the pubspec version', () {
    expect(appVersion, version);
  });

  test('CITATION.cff has the pubspec version', () {
    final cff = File('CITATION.cff').readAsStringSync();
    expect(RegExp(r'^version:\s*"?([0-9.]+)"?', multiLine: true).firstMatch(cff)!.group(1), version);
  });

  test('CHANGELOG.md starts with the pubspec version', () {
    final log = File('CHANGELOG.md').readAsStringSync();
    final first = RegExp(r'^## ([0-9.]+) \(\d{4}-\d{2}-\d{2}\)$', multiLine: true).firstMatch(log);
    expect(first?.group(1), version);
  });
}
