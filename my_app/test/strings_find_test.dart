import 'package:flutter_test/flutter_test.dart';
import 'package:zludo/models.dart';
import 'package:zludo/strings_find.dart';
import 'package:zludo/strings_request.dart';
import 'package:zludo/strings_subscription.dart';

void main() {
  final placeholder = RegExp(r'\{\w+\}');
  final all = {...findStrings, ...requestStrings, ...subscriptionStrings};

  test(
    'every find, request and subscription string exists in all eight languages',
    () {
      for (final e in all.entries) {
        for (final lang in AppLanguage.values) {
          expect(e.value[lang], isNotNull, reason: '${e.key} / ${lang.name}');
          expect(e.value[lang]!.trim(), isNotEmpty);
        }
      }
    },
  );

  // A translation left in English, or pasted in another language's script, is
  // caught here; whether the wording is natural still needs a native reader.
  test('every translation is written in its own language\'s script', () {
    final scripts = {
      AppLanguage.hindi: RegExp(r'[\u0900-\u097F]'),
      AppLanguage.marathi: RegExp(r'[\u0900-\u097F]'),
      AppLanguage.kannada: RegExp(r'[\u0C80-\u0CFF]'),
      AppLanguage.tamil: RegExp(r'[\u0B80-\u0BFF]'),
      AppLanguage.telugu: RegExp(r'[\u0C00-\u0C7F]'),
      AppLanguage.bengali: RegExp(r'[\u0980-\u09FF]'),
      AppLanguage.gujarati: RegExp(r'[\u0A80-\u0AFF]'),
    };
    for (final e in all.entries) {
      for (final s in scripts.entries) {
        expect(
          s.value.hasMatch(e.value[s.key]!),
          isTrue,
          reason: '${e.key} / ${s.key.name}: "${e.value[s.key]}"',
        );
      }
    }
  });

  test('translations keep the English placeholders', () {
    for (final e in all.entries) {
      final wanted = placeholder
          .allMatches(e.value[AppLanguage.english]!)
          .map((m) => m.group(0))
          .toSet();
      for (final lang in AppLanguage.values) {
        final got = placeholder
            .allMatches(e.value[lang]!)
            .map((m) => m.group(0))
            .toSet();
        expect(got, wanted, reason: '${e.key} / ${lang.name}');
      }
    }
  });
}
