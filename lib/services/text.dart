import '../models/recording.dart';

const _groups = {
  'a': 'àáảãạăằắẳẵặâầấẩẫậ',
  'e': 'èéẻẽẹêềếểễệ',
  'i': 'ìíỉĩị',
  'o': 'òóỏõọôồốổỗộơờớởỡợ',
  'u': 'ùúủũụưừứửữự',
  'y': 'ỳýỷỹỵ',
  'd': 'đ',
};

final Map<int, String> _foldMap = () {
  final m = <int, String>{};
  _groups.forEach((base, chars) {
    for (final c in chars.runes) {
      m[c] = base;
    }
    for (final c in chars.toUpperCase().runes) {
      m[c] = base;
    }
  });
  return m;
}();

/// Lower-case and strip Vietnamese diacritics ("Ngày bàn giao" -> "ngay ban giao").
/// Keeps the string length (one char in, one char out) so match offsets map back onto the original text.
String fold(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final f = _foldMap[r];
    if (f != null) {
      b.write(f);
    } else {
      b.writeCharCode(r < 0x80 ? (r >= 65 && r <= 90 ? r + 32 : r) : _lowerRune(r));
    }
  }
  return b.toString();
}

int _lowerRune(int r) {
  final s = String.fromCharCode(r).toLowerCase();
  return s.runes.length == 1 ? s.runes.first : r;
}

bool hasDiacritics(String s) => s.runes.any(_foldMap.containsKey);

/// "1:02:03" / "2:03".
String clock(int ms, {bool tenths = false}) {
  final t = Duration(milliseconds: ms < 0 ? 0 : ms);
  final h = t.inHours, m = t.inMinutes % 60, s = t.inSeconds % 60;
  final base = h > 0 ? '$h:${_pad2(m)}:${_pad2(s)}' : '$m:${_pad2(s)}';
  return tenths ? '$base.${(t.inMilliseconds % 1000) ~/ 100}' : base;
}

String _pad2(int v) => v.toString().padLeft(2, '0');

String _srtTime(int ms) {
  final t = Duration(milliseconds: ms < 0 ? 0 : ms);
  return '${_pad2(t.inHours)}:${_pad2(t.inMinutes % 60)}:${_pad2(t.inSeconds % 60)},'
      '${(t.inMilliseconds % 1000).toString().padLeft(3, '0')}';
}

/// Segments overlapping [from, to), clipped to it. With [rebase], times become relative to [from] (subtitles
/// for an exported clip start at 0).
List<Segment> sliceSegments(List<Segment> segs, int from, int to, {bool rebase = false}) {
  final out = <Segment>[];
  for (final s in segs) {
    if (s.t1 <= from || s.t0 >= to) continue;
    final a = s.t0 < from ? from : s.t0;
    final b = s.t1 > to ? to : s.t1;
    out.add(
      Segment(
        t0: rebase ? a - from : a,
        t1: rebase ? b - from : b,
        text: s.text,
        lang: s.lang,
        speaker: s.speaker,
        starred: s.starred,
      ),
    );
  }
  return out;
}

String speakerName(Recording r, String? key, String Function(String) fallback) {
  if (key == null) return '';
  final n = r.speakers[key];
  return (n == null || n.trim().isEmpty) ? fallback(key) : n;
}

/// SubRip subtitles. Speaker names are prefixed ("Lan: …") when set.
String toSrt(List<Segment> segs, String Function(String? key) speaker) {
  final b = StringBuffer();
  var i = 1;
  for (final s in segs) {
    if (s.text.trim().isEmpty) continue;
    final who = speaker(s.speaker);
    b
      ..writeln(i++)
      ..writeln('${_srtTime(s.t0)} --> ${_srtTime(s.t1 > s.t0 ? s.t1 : s.t0 + 500)}')
      ..writeln(who.isEmpty ? s.text.trim() : '$who: ${s.text.trim()}')
      ..writeln();
  }
  return b.toString();
}

/// Plain text with a time stamp (relative to [offsetMs] = 0 unless given) and speaker per line.
String toTxt(String title, List<Segment> segs, String Function(String? key) speaker, {bool times = true}) {
  final b = StringBuffer()
    ..writeln(title)
    ..writeln();
  String? lastWho;
  for (final s in segs) {
    if (s.text.trim().isEmpty) continue;
    final who = speaker(s.speaker);
    final head = [if (times) '[${clock(s.t0)}]', if (who.isNotEmpty && who != lastWho) '$who:'].join(' ');
    b.writeln(head.isEmpty ? s.text.trim() : '$head ${s.text.trim()}');
    lastWho = who.isEmpty ? lastWho : who;
  }
  return b.toString();
}

/// File-name-safe version of a title.
String safeName(String s) {
  final t = s.replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.isEmpty ? 'Voxlace' : (t.length > 60 ? t.substring(0, 60).trim() : t);
}

const _units = ['khong', 'mot', 'hai', 'ba', 'bon', 'nam', 'sau', 'bay', 'tam', 'chin'];

/// Folded spellings of [n] (0 ≤ n < 10^12) as Vietnamese words, for searching text where the recogniser
/// writes numbers out ("400" -> "bon tram"). Each word lists its common alternatives (nghìn/ngàn, lẻ/linh,
/// tư/bốn, lăm/năm); the product is capped so a long number can't blow up.
List<List<String>> _vnNumber(int n) {
  if (n == 0) {
    return [
      const ['khong'],
    ];
  }
  final out = <List<String>>[];
  void triple(int v, bool full) {
    final h = v ~/ 100, t = v ~/ 10 % 10, u = v % 10;
    if (full || h > 0) {
      out.addAll([
        [_units[h]],
        const ['tram'],
      ]);
    }
    if (t == 0) {
      if (u > 0) {
        if (full || h > 0) out.add(const ['le', 'linh']);
        out.add([_units[u]]);
      }
    } else if (t == 1) {
      out.add(const ['muoi']);
      if (u > 0) out.add(u == 5 ? const ['lam'] : [_units[u]]);
    } else {
      out.addAll([
        [_units[t]],
        const ['muoi'],
      ]);
      if (u == 4) {
        out.add(const ['tu', 'bon']);
      } else if (u == 5) {
        out.add(const ['lam', 'nam']);
      } else if (u > 0) {
        out.add([_units[u]]);
      }
    }
  }

  const names = [
    <String>[],
    ['nghin', 'ngan'],
    ['trieu'],
    ['ty'],
  ];
  final groups = <int>[];
  for (var v = n; v > 0; v ~/= 1000) {
    groups.add(v % 1000);
  }
  for (var g = groups.length - 1; g >= 0; g--) {
    if (groups[g] == 0) continue;
    triple(groups[g], g < groups.length - 1);
    if (g > 0) out.add(names[g]);
  }
  return out;
}

/// Alternatives to [folded] (a fold()ed query) with every number written as Vietnamese words:
/// "nam 400" -> ["nam bon tram"]; "105" -> ["mot tram le nam", "mot tram linh nam"]. Empty if there is no number.
List<String> numberVariants(String folded) {
  final re = RegExp(r'\d{1,3}(?:\.\d{3})+(?!\d)|\d+');
  if (!re.hasMatch(folded)) return const [];
  var outs = [''];
  var last = 0;
  for (final m in re.allMatches(folded)) {
    final digits = m[0]!.replaceAll('.', '');
    if (digits.length > 12) return const [];
    final words = _vnNumber(int.parse(digits));
    var spelled = [''];
    for (final alts in words) {
      spelled = [
        for (final s in spelled)
          for (final a in alts) s.isEmpty ? a : '$s $a',
      ].take(16).toList();
    }
    final before = folded.substring(last, m.start);
    outs = [
      for (final o in outs)
        for (final s in spelled) '$o$before$s',
    ].take(16).toList();
    last = m.end;
  }
  final tail = folded.substring(last);
  return [for (final o in outs) '$o$tail'];
}
