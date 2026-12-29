import 'package:material_ui/material_ui.dart';

import '../services/search.dart';
import '../theme.dart';

/// [text] with every match of [query] (with or without diacritics) highlighted.
List<InlineSpan> highlightSpans(String text, String query, BuildContext context, {int? current}) {
  final ranges = matchRanges(text, query);
  if (ranges.isEmpty) return [TextSpan(text: text)];
  final spans = <InlineSpan>[];
  var at = 0;
  for (var i = 0; i < ranges.length; i++) {
    final (a, b) = ranges[i];
    if (a > at) spans.add(TextSpan(text: text.substring(at, a)));
    spans.add(
      TextSpan(
        text: text.substring(a, b),
        style: TextStyle(
          backgroundColor: current == i ? AppColors.gold : AppColors.highlight,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    at = b;
  }
  if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
  return spans;
}
