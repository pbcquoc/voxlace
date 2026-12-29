import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models/recording.dart';
import '../services/languages.dart';
import '../services/packs.dart';
import '../services/text.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'home_screen.dart' show SearchBox;

/// The language's name in the app language, e.g. "Tiếng Nhật" / "Japanese".
String langLabel(TxLang l) => switch (l.name) {
  'vi' => t.langVi,
  'en' => t.langEn,
  'auto' => t.langAuto,
  final c => switch (langByCode(c)) {
    final x? => t.langName(x.code, en: x.en, vi: x.vi),
    null => c,
  },
};

String packSize(String pack) => fmtBytes(packs[pack]?.gzBytes ?? 0);

/// All languages tinyasr can transcribe: the bundled ones first, then downloaded, then the rest by name.
Future<TxLang?> showLanguageSheet(BuildContext context, {required TxLang current}) => showModalBottomSheet<TxLang>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _LanguageSheet(current: current),
);

/// Settings: the same list, where tapping a language downloads its pack in place (the sheet stays open).
Future<void> showDownloadLanguagesSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => const _LanguageSheet(current: TxLang(''), download: true),
);

class _LanguageSheet extends StatefulWidget {
  const _LanguageSheet({required this.current, this.download = false});
  final TxLang current;
  final bool download;

  @override
  State<_LanguageSheet> createState() => _LanguageSheetState();
}

/// Most spoken languages first (after the bundled and downloaded ones), then the rest by name.
const _popular = ['zh-Hans', 'es', 'hi', 'ar', 'fr', 'pt', 'ja', 'de', 'ko', 'id', 'th', 'tr', 'it', 'zh-Hant', 'yue'];

class _LanguageSheetState extends State<_LanguageSheet> {
  final query = TextEditingController();

  @override
  void initState() {
    super.initState();
    query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  /// The transcription language matching the app language (a German UI lists German near the top).
  static final _uiTx = switch (t.code) {
    'nb' => 'no-Bokmål',
    'uz' => 'uz-Latn',
    'ku' => 'ku-Kurmanji',
    'ckb' => 'ku-Sorani',
    'sr-Latn' => 'sr_latn',
    final c => c,
  };

  List<Lang> _list() {
    final p = Packs.instance;
    String name(Lang l) => t.langName(l.code, en: l.en, vi: l.vi);
    int rank(Lang l) => p.isBundled(l.pack)
        ? 0
        : p.path(l.pack) != null || l.code == _uiTx
        ? 1
        : _popular.contains(l.code)
        ? 2
        : 3;
    final q = fold(query.text.trim());
    final all = languages.where((l) {
      if (q.isEmpty) return true;
      return [l.vi, l.en, l.native, l.code, name(l)].any((s) => fold(s).contains(q));
    }).toList();
    all.sort((a, b) {
      final r = rank(a) - rank(b);
      if (r != 0) return r;
      if (rank(a) == 0) return languages.indexOf(a) - languages.indexOf(b); // vi, en, ru, uk
      if (rank(a) == 2) return _popular.indexOf(a.code) - _popular.indexOf(b.code);
      return fold(name(a)).compareTo(fold(name(b)));
    });
    return all;
  }

  @override
  Widget build(BuildContext context) {
    final list = _list();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.85,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                widget.download ? t.addLangs : t.pickLang,
                style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SearchBox(key: const Key('lang_search'), controller: query, hint: t.searchLang),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(child: Text(t.langNotFound, style: context.text.bodyLarge))
                  : ListenableBuilder(
                      listenable: Packs.instance,
                      builder: (context, _) => ListView.builder(
                        key: const Key('lang_list'),
                        itemCount: list.length,
                        itemBuilder: (context, i) => _row(list[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(Lang l) {
    final p = Packs.instance;
    final selected = widget.current.name == l.code;
    final local = t.langName(l.code, en: l.en, vi: l.vi);
    final status = p.isBundled(l.pack)
        ? t.langBuiltIn
        : p.downloading(l.pack)
        ? '${((p.progress[l.pack] ?? 0) * 100).floor()}%'
        : p.path(l.pack) != null
        ? t.langDownloaded
        : widget.download && p.failed.contains(l.pack)
        ? t.retry
        : packSize(l.pack);
    final muted = context.colors.onSurfaceVariant;
    return ListTile(
      key: Key('lang_${l.code}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      title: Row(
        children: [
          Flexible(
            child: Text(
              local,
              style: const TextStyle(fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (l.beta) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                t.langBeta,
                style: context.text.labelSmall?.copyWith(color: AppColors.warning, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ],
      ),
      subtitle: l.native != local ? Text(l.native, style: TextStyle(color: muted)) : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            status,
            style: context.text.bodySmall?.copyWith(color: muted, fontWeight: FontWeight.w600),
          ),
          if (p.path(l.pack) == null && !p.downloading(l.pack)) ...[
            const SizedBox(width: 4),
            Icon(Icons.download_rounded, size: 18, color: muted),
          ],
          if (selected) ...[const SizedBox(width: 8), Icon(Icons.check_rounded, color: context.colors.primary)],
        ],
      ),
      onTap: () {
        HapticFeedback.selectionClick();
        if (!widget.download) return Navigator.pop(context, TxLang(l.code));
        if (p.path(l.pack) == null && !p.downloading(l.pack)) p.download(l.pack);
      },
    );
  }
}
