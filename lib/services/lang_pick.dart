import 'languages.dart';

/// What the start of a recording sounds like, from tinylid's probabilities.
class LangPick {
  const LangPick(this.code, {required this.confident});

  /// App language code ([languages]).
  final String code;

  /// true: clearly this language (p >= [suggestP]), worth offering its download; false: only the most likely of the
  /// languages already on the phone (pre-selected, never a download).
  final bool confident;

  /// Thresholds measured on FLEURS (68 languages, 30 s parts and single ~10 s sentences) plus 8 s cuts and the
  /// 45-minute Vietnamese/English files (store/benchmark.md).
  static const suggestP = 0.6;
  static const _minP = 0.1, _ratio = 3.0, _ofBest = 0.8;

  /// tinylid codes are base languages ("zh", "sr", "uz", "no"); the app's are variants ("zh-Hans", "sr_latn"...).
  static String base(String code) => code.startsWith('ku') ? code : code.split(RegExp('[-_]')).first;

  /// [probs]: tinylid code -> probability. [onPhone]: app codes whose pack is installed (built in or downloaded).
  static LangPick? choose(Map<String, double> probs, Set<String> onPhone) {
    if (probs.isEmpty) return null;
    final byBase = <String, double>{};
    probs.forEach((k, v) => byBase[base(k)] = (byBase[base(k)] ?? 0) + v);
    // The first app language of each base (languages order: zh-Hans before zh-Hant, uz-Latn before uz-Cyrl...).
    String? app(String b) {
      for (final l in languages) {
        if (base(l.code) == b) return l.code;
      }
      return null;
    }

    final ranked = byBase.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final best = ranked.first;
    final bestApp = app(best.key);
    if (best.value >= suggestP && bestApp != null) return LangPick(bestApp, confident: true);
    // Not sure: the likeliest language already on the phone, if it clearly beats the others on the phone and is
    // about as likely as the overall best (a short or quiet clip; a wrong guess only costs a tap).
    final phoneBases = {for (final c in onPhone) base(c)};
    final mine = ranked.where((e) => phoneBases.contains(e.key)).toList();
    if (mine.isEmpty) return null;
    final p1 = mine.first.value, p2 = mine.length > 1 ? mine[1].value : 0.0;
    if (p1 >= _minP && p1 >= _ratio * p2 && p1 >= _ofBest * best.value) {
      final b = mine.first.key;
      final code = onPhone.firstWhere((c) => base(c) == b, orElse: () => app(b) ?? b);
      return LangPick(code, confident: false);
    }
    return null;
  }
}
