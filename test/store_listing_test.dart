import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The store listing in fastlane/ (read by F-Droid and Google Play) must fit
/// the stores' limits, and the current version code needs its changelog.
void main() {
  const dir = 'fastlane/metadata/android/en-US';
  String text(String name) => File('$dir/$name').readAsStringSync().trim();

  test('title, short and full description fit the store limits', () {
    expect(text('title.txt').length, inInclusiveRange(1, 30));
    expect(text('short_description.txt').length, inInclusiveRange(1, 80));
    expect(text('full_description.txt').length, inInclusiveRange(1, 4000));
  });

  test('the current version code has a changelog of at most 500 characters', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final code = RegExp(r'^version:\s*[0-9.]+\+([0-9]+)', multiLine: true).firstMatch(pubspec)?.group(1);
    expect(code, isNotNull, reason: 'pubspec.yaml version needs a +build number (the version code)');
    final log = File('$dir/changelogs/$code.txt');
    expect(log.existsSync(), isTrue, reason: 'add ${log.path}');
    expect(log.readAsStringSync().trim().length, inInclusiveRange(1, 500));
  });

  test('icon, feature graphic and screenshots are there', () {
    for (final f in [
      'assets/icon/icon.png',
      'assets/icon/foreground.png',
      'assets/icon/monochrome.png',
      '$dir/images/icon.png',
      '$dir/images/featureGraphic.png',
    ]) {
      expect(File(f).existsSync(), isTrue, reason: f);
    }
    final shots = Directory('$dir/images/phoneScreenshots').listSync().where((e) => e.path.endsWith('.png'));
    expect(shots.length, inInclusiveRange(2, 8));
  });

  test('the F-Droid recipe names the current version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(r'^version:\s*([0-9.]+)\+([0-9]+)', multiLine: true).firstMatch(pubspec)!;
    final recipe = File('tool/fdroid/io.github.saullocastro.pocket_ssh.yml').readAsStringSync();
    expect(recipe, contains('CurrentVersion: ${m.group(1)}\n'));
    expect(recipe, contains('CurrentVersionCode: ${m.group(2)}\n'));
  });
}
