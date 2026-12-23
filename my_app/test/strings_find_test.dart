import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models.dart';
import 'package:my_app/strings_find.dart';
import 'package:my_app/strings_request.dart';
import 'package:my_app/strings_subscription.dart';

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
