import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:voxlace/l10n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final d = DateTime(2026, 3, 7, 9, 5);

  test('Vietnamese keeps the original wording', () async {
    await L.load('vi');
    expect(t.hits(3), '3 kết quả');
    expect(t.recordingTitle(d), 'Ghi âm 7/3 09:05');
    expect(t.dateShort(d), '7/3/2026');
    expect(t.soundsLike('Tiếng Hàn'), 'Nghe như tiếng Hàn');
    expect(t.rangeLabel('0:10', '0:40', 4), '0:10 – 0:40 · 4 dòng');
    expect(t.decimal('1.5'), '1,5');
    expect(t.proBenefits.length, 3);
  });

  test('English keeps the original wording', () async {
    await L.load('en');
    expect(t.hits(1), '1 result');
    expect(t.hits(2), '2 results');
    expect(t.recordingTitle(d), 'Recording Mar 7, 09:05');
    expect(t.dateShort(d), 'Mar 7, 2026');
    expect(t.rangeLabel('0:10', '0:40', 1), '0:10 – 0:40 · 1 line');
    expect(t.matchOf(2, 7), '2 of 7');
    expect(t.decimal('1.5'), '1.5');
    expect(t.cancel, 'Cancel');
  });

  test('every UI language loads and formats', () async {
    for (final c in uiLanguages) {
      await L.load(c);
      expect(t.code, c);
      for (final n in [0, 1, 2, 3, 5, 11, 21, 101]) {
        for (final s in [t.hits(n), t.minutes(n), t.restored(n), t.imported(n), t.markersTitle(n)]) {
          expect(s, contains('$n'), reason: '$c $n $s');
        }
      }
      expect(t.recordingTitle(d), isNot(contains('{')), reason: c);
      expect(t.dateShort(d), isNotEmpty, reason: c); // may use native digits (my, bn…)
      expect(t.soundsLikeBody('Xy', '36 MB'), allOf(contains('y'), contains('36 MB')), reason: c);
      expect(t.langName('ko', en: 'Korean', vi: 'Tiếng Hàn'), isNotEmpty);
    }
  });

  test('device locale mapping', () {
    expect(uiLanguageFor(const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'VN')), 'zh-Hant');
    expect(uiLanguageFor(const Locale('zh', 'CN')), 'zh-Hans');
    expect(uiLanguageFor(const Locale('zh', 'TW')), 'zh-Hant');
    expect(uiLanguageFor(const Locale.fromSubtags(languageCode: 'sr', scriptCode: 'Latn')), 'sr-Latn');
    expect(uiLanguageFor(const Locale('nn')), 'nb');
    expect(uiLanguageFor(const Locale('de', 'AT')), 'de');
    expect(uiLanguageFor(const Locale('ca')), isNull);
  });
}
