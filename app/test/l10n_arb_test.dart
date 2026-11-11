import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the ARB source files: the three languages must stay in lockstep. Regenerate the
/// generated Dart with `flutter gen-l10n` after merging changes.
void main() {
  Map<String, dynamic> read(String locale) =>
      (jsonDecode(File('lib/l10n/app_$locale.arb').readAsStringSync()) as Map)
          .cast<String, dynamic>();

  Set<String> keysOf(Map<String, dynamic> document) =>
      document.keys.where((key) => !key.startsWith('@')).toSet();

  final placeholderPattern = RegExp(r'\{(\w+)\}');
  Set<String> placeholdersOf(String value) => placeholderPattern
      .allMatches(value)
      .map((match) => match.group(1)!)
      .toSet();

  late Map<String, dynamic> en;
  late Map<String, dynamic> zh;
  late Map<String, dynamic> ja;

  setUpAll(() {
    en = read('en');
    zh = read('zh');
    ja = read('ja');
  });

  test('every language defines exactly the template keys', () {
    final template = keysOf(en);
    expect(template, isNotEmpty);
    expect(keysOf(zh), template, reason: 'zh is missing or invents keys');
    expect(keysOf(ja), template, reason: 'ja is missing or invents keys');
  });

  test('locale declarations match the file names', () {
    expect(en['@@locale'], 'en');
    expect(zh['@@locale'], 'zh');
    expect(ja['@@locale'], 'ja');
  });

  test('translated values are non-empty strings', () {
    for (final document in [en, zh, ja]) {
      for (final key in keysOf(document)) {
        final value = document[key];
        expect(value, isA<String>(), reason: '$key must be a string');
        expect((value as String).trim(), isNotEmpty, reason: '$key must not be blank');
      }
    }
  });

  test('placeholder names agree across languages', () {
    for (final key in keysOf(en)) {
      final expected = placeholdersOf(en[key] as String);
      expect(
        placeholdersOf(zh[key] as String),
        expected,
        reason: 'zh placeholder mismatch for $key',
      );
      expect(
        placeholdersOf(ja[key] as String),
        expected,
        reason: 'ja placeholder mismatch for $key',
      );
    }
  });

  test('the template documents every placeholder as a String', () {
    for (final key in keysOf(en)) {
      final expected = placeholdersOf(en[key] as String);
      final metadata = en['@$key'];
      if (expected.isEmpty) continue;
      expect(metadata, isA<Map>(), reason: '@$key metadata is missing');
      final placeholders =
          ((metadata as Map)['placeholders'] as Map?)?.cast<String, dynamic>() ?? const {};
      expect(
        placeholders.keys.toSet(),
        expected,
        reason: '@$key placeholder metadata mismatch',
      );
      for (final entry in placeholders.entries) {
        expect(
          (entry.value as Map)['type'],
          'String',
          reason: '@$key/${entry.key} must be declared as a String placeholder',
        );
      }
    }
  });

  test('no ICU plural/select in this project', () {
    final icu = RegExp(r',\s*(plural|select|selectordinal)\s*,');
    for (final document in [en, zh, ja]) {
      for (final key in keysOf(document)) {
        expect(
          icu.hasMatch(document[key] as String),
          isFalse,
          reason: '$key must avoid ICU plurals; rephrase the English copy',
        );
      }
    }
  });
}
