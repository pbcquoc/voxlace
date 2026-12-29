import 'package:flutter_test/flutter_test.dart';
import 'package:voxlace/services/lang_pick.dart';

void main() {
  const phone = {'vi', 'en', 'ru', 'uk'};
  test('clear other language: confident, offers the download', () {
    final p = LangPick.choose({'ko': 0.92, 'ja': 0.03}, phone)!;
    expect((p.code, p.confident), ('ko', true));
  });
  test('short quiet Vietnamese clip (owner test 2026-12-29): Vietnamese, not confident', () {
    final p = LangPick.choose({'ko': 0.20, 'vi': 0.19, 'kk': 0.09, 'pt': 0.07, 'other': 0.05}, phone)!;
    expect((p.code, p.confident), ('vi', false));
  });
  test('unsure and the phone languages are not close to the best: nothing', () {
    expect(LangPick.choose({'ko': 0.45, 'vi': 0.15, 'ja': 0.2}, phone), isNull);
  });
  test('variants map to the first app code', () {
    expect(LangPick.choose({'zh': 0.9}, phone)!.code, 'zh-Hans');
    expect(LangPick.choose({'uz': 0.9}, phone)!.code, 'uz-Latn');
  });
  test('downloaded language counts as on the phone', () {
    final p = LangPick.choose({'ja': 0.4, 'ko': 0.1}, {...phone, 'ja'})!;
    expect((p.code, p.confident), ('ja', false));
  });
}
