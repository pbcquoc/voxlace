import '../models/recording.dart';
import 'library.dart';
import 'text.dart';

class SearchHit {
  SearchHit(this.rec, this.index, this.seg, this.start, this.length, this.exact);
  final Recording rec;

  /// Segment index in the recording's transcript.
  final int index;
  final Segment seg;

  /// Match position inside [seg].text.
  final int start;
  final int length;

  /// The query matched with the same diacritics (ranked first).
  final bool exact;
}

/// Finds [query] in transcripts. Vietnamese works with or without diacritics: "ngay ban giao" finds
/// "ngày bàn giao"; a query typed with diacritics ranks exact matches first. Edited text is what gets searched.
List<SearchHit> search(String query, {String? recId, int limit = 300}) {
  final q = query.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (q.isEmpty) return const [];
  final lib = Library.instance;
  final fq = fold(q);
  final lq = q.toLowerCase();
  // Vietnamese transcripts spell numbers out, so "400" also looks for "bốn trăm".
  final alts = numberVariants(fq);
  final exactHits = <SearchHit>[], foldedHits = <SearchHit>[];
  for (final r in lib.items) {
    if (recId != null && r.id != recId) continue;
    final segs = lib.segments(r.id);
    for (var i = 0; i < segs.length; i++) {
      final s = segs[i];
      final text = s.text;
      final ft = fold(text);
      final at = ft.indexOf(fq);
      if (at >= 0) {
        final exact = text.toLowerCase().substring(at, at + fq.length) == lq;
        (exact ? exactHits : foldedHits).add(SearchHit(r, i, s, at, fq.length, exact));
      } else {
        for (final a in alts) {
          final j = ft.indexOf(a);
          if (j < 0) continue;
          foldedHits.add(SearchHit(r, i, s, j, a.length, false));
          break; // one hit per segment
        }
      }
      if (exactHits.length + foldedHits.length >= limit) break;
    }
  }
  return [...exactHits, ...foldedHits];
}

/// All match ranges of [query] inside [text] (for highlighting).
List<(int, int)> matchRanges(String text, String query) {
  final q = fold(query.trim().replaceAll(RegExp(r'\s+'), ' '));
  if (q.isEmpty) return const [];
  final ft = fold(text);
  final out = <(int, int)>[];
  for (final p in [q, ...numberVariants(q)]) {
    var from = 0;
    while (true) {
      final at = ft.indexOf(p, from);
      if (at < 0) break;
      out.add((at, at + p.length));
      from = at + p.length;
    }
    if (out.isNotEmpty) break;
  }
  return out;
}
