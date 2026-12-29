import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models/recording.dart';
import '../services/library.dart';
import '../services/media.dart';
import '../services/search.dart';
import '../services/text.dart';
import '../services/transcriber.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/highlight_text.dart';
import 'record_screen.dart';
import 'recording_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  /// Other UI languages have longer import labels (German, Tamil, Japanese…): both bottom buttons get the same width.
  static final _wide = t.code != 'vi' && t.code != 'en';

  final query = TextEditingController();
  final _focus = FocusNode();
  StreamSubscription<List<PickedFile>>? _incoming;
  bool importing = false;

  /// Set by UI tests: the Files picker opens here (keeps the phone's own Recents off camera).
  static String? pickStartDir;

  @override
  void initState() {
    super.initState();
    query.addListener(() => setState(() {}));
    _incoming = Media.incoming().listen(_importPicked);
    Media.takeIncoming().then((l) {
      if (l.isNotEmpty) _importPicked(l);
    });
  }

  @override
  void dispose() {
    _incoming?.cancel();
    query.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _record() async {
    HapticFeedback.mediumImpact();
    await Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const RecordScreen()));
  }

  Future<void> _import() async {
    final picked = await Media.pickAudio(dir: pickStartDir);
    if (picked.isNotEmpty) await _importPicked(picked);
  }

  /// Imports files (from the picker or the Share menu) and opens the last one.
  Future<void> _importPicked(List<PickedFile> files) async {
    if (!mounted || files.isEmpty) return;
    setState(() => importing = true);
    Recording? last;
    var ok = 0;
    for (final f in files) {
      try {
        last = await Library.instance.importFile(f.path, f.name, f.ext);
        ok++;
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.importFailed)));
      }
    }
    if (!mounted) return;
    setState(() => importing = false);
    if (ok > 1) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.imported(ok))));
    if (last != null) openRecording(last);
  }

  void openRecording(Recording r, {int? atMs, String? find}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RecordingScreen(rec: r, startAt: atMs, initialQuery: find),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lib = Library.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([lib, Transcriber.instance]),
      builder: (context, _) {
        final q = query.text.trim();
        return Scaffold(
          appBar: AppBar(
            title: Text(t.appName),
            centerTitle: false,
            titleTextStyle: context.text.headlineSmall?.copyWith(color: context.colors.onSurface),
            actions: [
              IconButton(
                key: const Key('home_settings'),
                tooltip: t.settings,
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
              ),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: SearchBox(key: const Key('home_search'), controller: query, focus: _focus, hint: t.searchAll),
              ),
              Expanded(child: q.isEmpty ? _list(lib) : _results(q)),
            ],
          ),
          bottomNavigationBar: q.isNotEmpty
              ? null
              : SafeArea(
                  minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        flex: _wide ? 1 : 3,
                        child: GradientButton(
                          key: const Key('home_record'),
                          label: t.record,
                          icon: Icons.mic_rounded,
                          onTap: _record,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: _wide ? 1 : 2,
                        child: SizedBox(
                          height: 58,
                          child: OutlinedButton.icon(
                            key: const Key('home_import'),
                            onPressed: importing ? null : _import,
                            icon: importing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.file_open_outlined),
                            label: _wide
                                ? Text(
                                    t.importFile,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 14, height: 1.15),
                                  )
                                : FittedBox(fit: BoxFit.scaleDown, child: Text(t.importFile, maxLines: 1)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }

  Widget _list(Library lib) {
    final mine = lib.items.where((r) => r.source != Source.sample).toList();
    final samples = lib.items.where((r) => r.source == Source.sample).toList();
    return ListView(
      key: const Key('home_list'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (mine.isEmpty) _empty(),
        for (final r in mine) ...[RecordingCard(rec: r, onTap: () => openRecording(r)), const SizedBox(height: 10)],
        if (samples.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final r in samples) ...[
            RecordingCard(rec: r, onTap: () => openRecording(r)),
            const SizedBox(height: 10),
          ],
        ],
        const SizedBox(height: 6),
        Center(
          child: Text(
            t.offlineNote,
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  Widget _empty() => Padding(
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 18),
    child: Column(
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(24)),
          child: const Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 40),
        ),
        const SizedBox(height: 14),
        Text(t.emptyTitle, style: context.text.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 6),
        Text(
          t.emptyBody,
          textAlign: TextAlign.center,
          style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
        ),
      ],
    ),
  );

  Widget _results(String q) {
    final hits = search(q);
    if (hits.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(Icons.search_off_rounded, size: 48, color: context.colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(t.noResults(q), textAlign: TextAlign.center, style: context.text.titleMedium),
          const SizedBox(height: 8),
          Text(
            t.searchTip,
            textAlign: TextAlign.center,
            style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant),
          ),
        ],
      );
    }
    return ListView.separated(
      key: const Key('home_results'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: hits.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(left: 4, top: 4),
            child: Text(t.hits(hits.length), style: context.text.labelLarge),
          );
        }
        final h = hits[i - 1];
        return SearchHitCard(
          key: Key('hit_${i - 1}'),
          hit: h,
          query: q,
          onOpen: () => openRecording(h.rec, atMs: h.seg.t0, find: q),
          onPlay: () => openRecording(h.rec, atMs: h.seg.t0, find: q),
        );
      },
    );
  }
}

class SearchBox extends StatelessWidget {
  const SearchBox({super.key, required this.controller, required this.hint, this.focus, this.trailing});
  final TextEditingController controller;
  final FocusNode? focus;
  final String hint;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focus,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: controller.text.isEmpty
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?trailing,
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    controller.clear();
                    FocusScope.of(context).unfocus();
                  },
                ),
              ],
            ),
      filled: true,
      fillColor: context.cardColor,
      contentPadding: const EdgeInsets.symmetric(vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    ),
  );
}

class RecordingCard extends StatelessWidget {
  const RecordingCard({super.key, required this.rec, required this.onTap});
  final Recording rec;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = rec;
    final (label, color, icon) = statusOf(r);
    return AppCard(
      key: Key('rec_${r.id}'),
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: (r.source == Source.sample ? AppColors.gold : AppColors.brand).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              r.source == Source.imported
                  ? Icons.audio_file_rounded
                  : (r.source == Source.sample ? Icons.auto_awesome_rounded : Icons.mic_rounded),
              color: r.source == Source.sample ? const Color(0xFFB07800) : AppColors.brand,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.title,
                  textDirection: contentDir(r.title),
                  style: context.text.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  [t.dateShort(r.created), clock(r.durationMs), r.formatLabel].where((s) => s.isNotEmpty).join(' · '),
                  style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Chip2(label: label, color: color, icon: icon),
                    if (r.source == Source.sample) Chip2(label: t.sampleBadge, color: const Color(0xFFB07800)),
                    if (r.interrupted) Chip2(label: t.interruptedBadge, color: AppColors.warning),
                    if (r.recovered) Chip2(label: t.recoveredBadge, color: AppColors.warning),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

(String, Color, IconData) statusOf(Recording r) {
  final pct = (r.txProgress * 100).floor();
  final tx = Transcriber.instance;
  return switch (r.txState) {
    TxState.none => (t.stNone, Colors.grey, Icons.notes_rounded),
    TxState.queued => (t.stQueued, AppColors.brand, Icons.schedule_rounded),
    TxState.running => (
      tx.isActive(r) ? t.stRunning(pct) : t.stPaused(pct),
      AppColors.brand,
      Icons.hourglass_top_rounded,
    ),
    TxState.paused => (t.stPaused(pct), AppColors.warning, Icons.pause_circle_outline_rounded),
    TxState.done => (t.stDone, AppColors.success, Icons.check_circle_outline_rounded),
    TxState.failed => (t.stFailed, AppColors.danger, Icons.error_outline_rounded),
  };
}

class Chip2 extends StatelessWidget {
  const Chip2({super.key, required this.label, required this.color, this.icon});
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
        Flexible(
          child: Text(
            label,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

class SearchHitCard extends StatelessWidget {
  const SearchHitCard({super.key, required this.hit, required this.query, required this.onOpen, required this.onPlay});
  final SearchHit hit;
  final String query;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final segs = Library.instance.segments(hit.rec.id);
    final before = hit.index > 0 ? segs[hit.index - 1].text : '';
    final after = hit.index + 1 < segs.length ? segs[hit.index + 1].text : '';
    return AppCard(
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  hit.rec.title,
                  textDirection: contentDir(hit.rec.title),
                  style: context.text.labelLarge?.copyWith(color: AppColors.brand),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(clock(hit.seg.t0), style: context.text.labelMedium),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text.rich(
                  textDirection: contentDir(hit.seg.text),
                  TextSpan(
                    style: context.text.bodyMedium,
                    children: [
                      if (before.isNotEmpty)
                        TextSpan(
                          text: '…${_tail(before)} ',
                          style: TextStyle(color: context.colors.onSurfaceVariant),
                        ),
                      ...highlightSpans(hit.seg.text, query, context),
                      if (after.isNotEmpty)
                        TextSpan(
                          text: ' ${_head(after)}…',
                          style: TextStyle(color: context.colors.onSurfaceVariant),
                        ),
                    ],
                  ),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 48,
                height: 48,
                child: IconButton.filledTonal(
                  key: Key('hit_play_${hit.rec.id}_${hit.index}'),
                  tooltip: t.listenFrom(clock(hit.seg.t0)),
                  onPressed: onPlay,
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _tail(String s) => s.length <= 60 ? s : s.substring(s.length - 60).replaceFirst(RegExp(r'^\S*\s'), '');
  static String _head(String s) => s.length <= 60 ? s : s.substring(0, 60).replaceFirst(RegExp(r'\s\S*$'), '');
}
