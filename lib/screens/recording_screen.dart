import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../l10n.dart';
import '../models/recording.dart';
import '../services/asr.dart';
import '../services/lang_pick.dart';
import '../services/languages.dart';
import '../services/library.dart';
import '../services/packs.dart';
import '../services/player.dart';
import '../services/purchase_service.dart';
import '../services/search.dart';
import '../services/text.dart';
import '../services/transcriber.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/highlight_text.dart';
import '../widgets/player_bar.dart';
import 'export_sheet.dart';
import 'language_sheet.dart';
import 'home_screen.dart' show SearchBox;
import 'paywall_screen.dart';

/// One recording: player + transcript (tap a line to jump there), search inside, edit, speakers, export.
class RecordingScreen extends StatefulWidget {
  const RecordingScreen({super.key, required this.rec, this.startAt, this.initialQuery, this.autoplay = false});
  final Recording rec;

  /// Open at this time (from a search hit).
  final int? startAt;
  final String? initialQuery;
  final bool autoplay;

  @override
  State<RecordingScreen> createState() => RecordingScreenState();
}

/// A row in the transcript list: a line or a marker.
class _Row {
  _Row.seg(this.seg, this.segIndex) : marker = null, markerIndex = -1;
  _Row.marker(this.marker, this.markerIndex) : seg = null, segIndex = -1;
  final Segment? seg;
  final int segIndex;
  final Marker? marker;
  final int markerIndex;
  int get ms => seg?.t0 ?? marker!.ms;
}

class RecordingScreenState extends State<RecordingScreen> {
  Recording get rec => widget.rec;
  final player = PlayerService.instance;
  final tx = Transcriber.instance;
  final lib = Library.instance;
  final items = ItemScrollController();
  final positions = ItemPositionsListener.create();

  final query = TextEditingController();
  bool searching = false;
  List<int> matches = []; // segment indexes
  int current = 0;

  /// Range selection for export (segment indexes).
  bool selecting = false;
  int? selA, selB;

  bool follow = true;
  int _lastActive = -1;
  DateTime _userScrolledAt = DateTime(2000);
  bool _bannerHidden = false;

  TxLang lang = TxLang.auto;
  bool _quietQuery = false;

  /// Language heard at the start of a recording not transcribed yet (pre-selected unless the user picked one).
  static final Map<String, Map<String, double>> _heard = {};
  bool _userPicked = false;
  bool _listening = false;
  String? _detected;

  @override
  void initState() {
    super.initState();
    lang = rec.txState == TxState.none && rec.txLang == TxLang.auto ? _defaultLang() : rec.txLang;
    player.addListener(_onPlayer);
    query.addListener(_onQuery);
    _load();
    Packs.instance.addListener(_onPacks);
  }

  TxLang _defaultLang() => switch (t.code) {
    'vi' => TxLang.vi,
    'en' => TxLang.en,
    _ => TxLang.auto,
  };

  Future<void> _load() async {
    await player.load(lib.audioPath(rec), title: rec.title);
    unawaited(_preselectLanguage());
    if (widget.initialQuery != null) {
      // Set the query without its animated scroll: on a long transcript it raced the jump below and could stop
      // short of the hit (measured on a 313-line file).
      _quietQuery = true;
      searching = true;
      query.text = widget.initialQuery!;
      _quietQuery = false;
    }
    if (widget.startAt != null) {
      await player.seek(widget.startAt!);
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToMs(widget.startAt!, jump: true));
      if (widget.autoplay) await player.play();
    } else if (matches.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSeg(matches[0], jump: true));
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    player.removeListener(_onPlayer);
    Packs.instance.removeListener(_onPacks);
    player.pause();
    query.dispose();
    super.dispose();
  }

  List<Segment> get segs => rec.txState == TxState.done ? lib.segments(rec.id) : (tx.live[rec.id] ?? const []);

  List<_Row> _rows() {
    final s = segs;
    final out = <_Row>[];
    final ms = [...rec.markers]..sort((a, b) => a.ms.compareTo(b.ms));
    var mi = 0;
    for (var i = 0; i < s.length; i++) {
      while (mi < ms.length && ms[mi].ms <= s[i].t0) {
        out.add(_Row.marker(ms[mi], rec.markers.indexOf(ms[mi])));
        mi++;
      }
      out.add(_Row.seg(s[i], i));
    }
    if (s.isNotEmpty || rec.txState == TxState.done) {
      for (; mi < ms.length; mi++) {
        out.add(_Row.marker(ms[mi], rec.markers.indexOf(ms[mi])));
      }
    }
    return out;
  }

  int activeIndex() {
    final s = segs;
    final at = player.ms;
    for (var i = 0; i < s.length; i++) {
      if (at >= s[i].t0 && at < (i + 1 < s.length ? s[i + 1].t0 : s[i].t1 + 400)) return i;
    }
    return -1;
  }

  void _onPlayer() {
    if (!mounted) return;
    final a = activeIndex();
    if (a != _lastActive) {
      _lastActive = a;
      final idle = DateTime.now().difference(_userScrolledAt).inSeconds > 4;
      if (follow && player.playing && a >= 0 && idle && !selecting) _scrollToSeg(a);
      setState(() {});
    }
  }

  void _scrollToSeg(int segIndex, {bool jump = false}) {
    final rows = _rows();
    final i = rows.indexWhere((r) => r.segIndex == segIndex);
    if (i < 0 || !items.isAttached) return;
    jump
        ? items.jumpTo(index: i, alignment: 0.25)
        : items.scrollTo(index: i, alignment: 0.25, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
  }

  void _scrollToMs(int ms, {bool jump = false}) {
    final s = segs;
    var best = -1;
    for (var i = 0; i < s.length; i++) {
      if (s[i].t0 <= ms + 50) best = i;
    }
    if (best >= 0) _scrollToSeg(best, jump: jump);
  }

  void _onQuery() {
    final q = query.text.trim();
    final hits = q.isEmpty ? <SearchHit>[] : search(q, recId: rec.id);
    matches = [for (final h in hits) h.index]..sort();
    current = 0;
    if (matches.isNotEmpty && !_quietQuery) _scrollToSeg(matches[0]);
    setState(() {});
  }

  void _step(int d) {
    if (matches.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => current = (current + d) % matches.length);
    _scrollToSeg(matches[current]);
  }

  bool get canUseFully => PurchaseService.instance.isPro || rec.source == Source.sample || rec.free;

  // Actions ---------------------------------------------------------------

  /// A pack download started from the Detect suggestion: transcription starts by itself when it is on the phone.
  String? _startAfter;
  bool _checking = false;

  /// Listens to the first 90 s (~0.4 s on an iPhone 12) and selects the language it hears, so the right one,
  /// or its download, is already there. Skipped while another transcription is running (same engine queue).
  Future<void> _preselectLanguage() async {
    if (rec.txState != TxState.none || rec.source == Source.sample || tx.activeId != null) return;
    final probs = _heard[rec.id] ?? await _listen();
    if (probs == null || !mounted) return;
    final pick = LangPick.choose(probs, _onPhone());
    if (pick == null || _userPicked || rec.txState != TxState.none) return;
    setState(() {
      lang = TxLang(pick.code);
      _detected = pick.code;
    });
  }

  /// App codes whose pack is on the phone (built in or downloaded).
  Set<String> _onPhone() => {
    for (final l in languages)
      if (Packs.instance.path(l.pack) != null) l.code,
  };

  /// tinylid's probabilities for the start of the recording (cached per recording), null if it can't listen.
  Future<Map<String, double>?> _listen() async {
    final packs = Packs.instance;
    if (packs.lid.isEmpty) return null;
    if (mounted) setState(() => _listening = true);
    try {
      final d = await Asr.instance.detect(audio: lib.audioPath(rec), lid: packs.lid, vad: packs.vad);
      return _heard[rec.id] = d.probs;
    } catch (_) {
      return null;
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  Future<void> _transcribe() async {
    final isPro = PurchaseService.instance.isPro;
    if (!isPro && rec.source != Source.sample && !rec.free && lib.freeUsed) {
      await PaywallScreen.show(context, reason: t.freeTxUsed);
      if (!PurchaseService.instance.isPro) return;
    }
    HapticFeedback.mediumImpact();
    if (lang == TxLang.auto && rec.source != Source.sample && !await _suggestLanguage()) return;
    await tx.start(rec, lang);
  }

  /// Detect only chooses among the languages on the phone: listen to the start first and, if it is clearly
  /// another language, offer its pack. false: the user went to download it (transcription starts afterwards).
  Future<bool> _suggestLanguage() async {
    final packs = Packs.instance;
    setState(() => _checking = true);
    final probs = _heard[rec.id] ?? await _listen();
    if (!mounted) return false;
    setState(() => _checking = false);
    final pick = probs == null ? null : LangPick.choose(probs, _onPhone());
    final l = pick == null || !pick.confident ? null : langByCode(pick.code);
    if (l == null || packs.path(l.pack) != null) return true;
    final name = langLabel(TxLang(l.code));
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('lang_suggest'),
        title: Text(t.soundsLike(name)),
        content: Text(t.soundsLikeBody(name, packSize(l.pack))),
        actions: [
          TextButton(
            key: const Key('lang_suggest_keep'),
            onPressed: () => Navigator.pop(c, false),
            child: Text(t.keepDetect),
          ),
          FilledButton(
            key: const Key('lang_suggest_download'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(t.downloadLangShort(name)),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return go == false;
    setState(() {
      lang = TxLang(l.code);
      _startAfter = l.pack;
    });
    unawaited(packs.download(l.pack));
    return false;
  }

  Future<void> _retranscribe() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t.retranscribe),
        content: Text(t.retranscribeBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t.retranscribe)),
        ],
      ),
    );
    if (ok != true) return;
    await tx.discard(rec);
    setState(() {});
  }

  Future<void> _seek(Segment s) async {
    HapticFeedback.selectionClick();
    await player.seek(s.t0, play: true);
  }

  Future<void> _segmentMenu(Segment s, int index) async {
    HapticFeedback.selectionClick();
    final a = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                s.text,
                textDirection: contentDir(s.text),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodyMedium,
              ),
            ),
            _menu(c, 'play', Icons.play_arrow_rounded, t.playFromHere),
            _menu(c, 'edit', Icons.edit_rounded, t.editText),
            _menu(c, 'speaker', Icons.person_rounded, t.setSpeaker),
            _menu(c, 'star', s.starred ? Icons.star_rounded : Icons.star_border_rounded, s.starred ? t.unstar : t.star),
            _menu(c, 'copy', Icons.copy_rounded, t.copyText),
            _menu(c, 'select', Icons.content_cut_rounded, t.selectFromHere),
          ],
        ),
      ),
    );
    if (!mounted || a == null) return;
    switch (a) {
      case 'play':
        await _seek(s);
      case 'edit':
        await editText(s);
      case 'speaker':
        await _speaker(index);
      case 'star':
        s.starred = !s.starred;
        await lib.saveSegments(rec, lib.segments(rec.id));
        setState(() {});
      case 'copy':
        await Clipboard.setData(ClipboardData(text: s.text));
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.copied)));
      case 'select':
        startSelect(index);
    }
  }

  Widget _menu(BuildContext c, String v, IconData i, String label) =>
      ListTile(key: Key('seg_menu_$v'), leading: Icon(i), title: Text(label), onTap: () => Navigator.pop(c, v));

  Future<void> editText(Segment s) async {
    final ctl = TextEditingController(text: s.text);
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${t.editText} · ${clock(s.t0)}'),
        content: TextField(
          key: const Key('edit_field'),
          controller: ctl,
          autofocus: true,
          maxLines: 6,
          minLines: 2,
          textCapitalization: TextCapitalization.sentences,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t.cancel)),
          FilledButton(
            key: const Key('edit_save'),
            onPressed: () => Navigator.pop(c, ctl.text.trim()),
            child: Text(t.save),
          ),
        ],
      ),
    );
    if (v == null || v.isEmpty || v == s.text) return;
    await applyEdit(s, v);
  }

  /// Saves an edited line (also used by UI tests, where the keyboard can't type).
  Future<void> applyEdit(Segment s, String text) async {
    s
      ..text = text
      ..edited = true;
    await lib.saveSegments(rec, lib.segments(rec.id));
    HapticFeedback.lightImpact();
    _onQuery();
  }

  Future<void> _speaker(int index) async {
    final all = lib.segments(rec.id);
    final s = all[index];
    final keys = {...rec.speakers.keys, for (final x in all) ?x.speaker}.toList()..sort();
    var following = true;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(t.setSpeaker, style: context.text.titleMedium),
              ),
              for (final k in keys)
                ListTile(
                  key: Key('speaker_$k'),
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: speakerColor(k).withValues(alpha: 0.18),
                    child: Text(
                      k,
                      style: TextStyle(color: speakerColor(k), fontWeight: FontWeight.w800),
                    ),
                  ),
                  title: Text(speakerName(rec, k, t.speakerN)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: Key('speaker_rename_$k'),
                        tooltip: t.renameSpeaker,
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () async {
                          await renameSpeaker(k);
                          set(() {});
                        },
                      ),
                      if (s.speaker == k) const Icon(Icons.check_rounded, color: AppColors.brand),
                    ],
                  ),
                  onTap: () => Navigator.pop(c, k),
                ),
              ListTile(
                key: const Key('speaker_new'),
                leading: const Icon(Icons.person_add_alt_1_rounded),
                title: Text(t.newSpeaker),
                onTap: () => Navigator.pop(c, '${keys.length + 1}'),
              ),
              ListTile(
                leading: const Icon(Icons.person_off_outlined),
                title: Text(t.noSpeaker),
                onTap: () => Navigator.pop(c, ''),
              ),
              CheckboxListTile(
                value: following,
                onChanged: (v) => set(() => following = v ?? true),
                title: Text(t.applyToFollowing, style: context.text.bodyMedium),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    await assignSpeaker(index, picked.isEmpty ? null : picked, following: following);
  }

  /// Sets the speaker of line [index]; with [following], also of the next lines that had the same speaker as it.
  Future<void> assignSpeaker(int index, String? key, {bool following = true}) async {
    final all = lib.segments(rec.id);
    final old = all[index].speaker;
    all[index].speaker = key;
    if (following) {
      for (var i = index + 1; i < all.length && all[i].speaker == old; i++) {
        all[i].speaker = key;
      }
    }
    if (key != null) rec.speakers.putIfAbsent(key, () => '');
    await lib.save(rec);
    await lib.saveSegments(rec, all);
    setState(() {});
  }

  Future<void> renameSpeaker(String key) async {
    final ctl = TextEditingController(text: rec.speakers[key] ?? '');
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t.renameSpeaker),
        content: TextField(
          controller: ctl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(hintText: t.speakerN(key)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: Text(t.save)),
        ],
      ),
    );
    if (v == null) return;
    rec.speakers[key] = v;
    await lib.save(rec);
    await lib.saveSegments(rec, lib.segments(rec.id));
    setState(() {});
  }

  void startSelect(int index) {
    HapticFeedback.selectionClick();
    setState(() {
      selecting = true;
      selA = index;
      selB = null;
      searching = false;
    });
    // Closing the search bar rebuilds the list from the top; keep the chosen line in view.
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSeg(index, jump: true));
  }

  void tapSelect(int index) {
    HapticFeedback.selectionClick();
    setState(() {
      if (selA == null || selB != null) {
        selA = index;
        selB = null;
      } else {
        selB = index;
        if (selB! < selA!) {
          final x = selA;
          selA = selB;
          selB = x;
        }
      }
    });
  }

  (int, int)? get selRange {
    if (selA == null) return null;
    final s = segs;
    final a = s[selA!], b = s[selB ?? selA!];
    return (a.t0, b.t1);
  }

  Future<void> _export() async {
    if (rec.txState != TxState.done) {
      await ExportSheet.show(context, rec, onSelectRange: () => startSelect(0));
      return;
    }
    await ExportSheet.show(context, rec, onSelectRange: () => startSelect(activeIndex() < 0 ? 0 : activeIndex()));
  }

  Future<void> _exportRange() async {
    final r = selRange;
    if (r == null) return;
    if (!canUseFully) {
      await PaywallScreen.show(context, reason: t.freeExportLocked);
      if (!PurchaseService.instance.isPro) return;
    }
    if (!mounted) return;
    await ExportSheet.shareClip(context, rec, r.$1, r.$2);
  }

  Future<void> _more(String v) async {
    switch (v) {
      case 'rename':
        final ctl = TextEditingController(text: rec.title);
        final name = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(t.rename),
            content: TextField(
              controller: ctl,
              autofocus: true,
              decoration: InputDecoration(hintText: t.nameHint),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: Text(t.cancel)),
              FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: Text(t.save)),
            ],
          ),
        );
        if (name != null && name.isNotEmpty) {
          rec.title = name;
          await lib.save(rec);
          setState(() {});
        }
      case 'info':
        await _info();
      case 'retranscribe':
        await _retranscribe();
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(t.deleteRecTitle),
            content: Text(t.deleteRecBody),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t.cancel)),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                onPressed: () => Navigator.pop(c, true),
                child: Text(t.delete),
              ),
            ],
          ),
        );
        if (ok == true) {
          if (tx.isActive(rec)) await tx.cancel(rec);
          await player.stop();
          await lib.delete(rec);
          if (mounted) Navigator.pop(context);
        }
    }
  }

  Future<void> _info() => showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          key: const Key('info_sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(rec.title, textDirection: contentDir(rec.title), style: context.text.titleMedium),
            const SizedBox(height: 12),
            _kv(t.infoDuration, clock(rec.durationMs)),
            _kv(
              t.infoFormat,
              [
                rec.formatLabel,
                if (rec.sampleRate > 0) '${(rec.sampleRate / 1000).toStringAsFixed(1)} kHz',
                if (rec.channels > 0) rec.channels == 1 ? 'mono' : 'stereo',
              ].join(' · '),
            ),
            _kv(t.infoSize, fmtBytes(rec.bytes)),
            if (rec.origName != null) _kv(t.infoOrig, rec.origName!),
            _kv(t.infoCreated, t.dateShort(rec.created)),
            if (rec.txState == TxState.done) _kv(t.infoLang, _langName(rec.txLang)),
            if (rec.source == Source.imported) ...[
              const SizedBox(height: 8),
              Text(t.keptOriginal, style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant)),
            ],
          ],
        ),
      ),
    ),
  );

  String _langName(TxLang l) => langLabel(l);

  void _onPacks() {
    if (!mounted) return;
    final pack = _startAfter;
    if (pack != null && Packs.instance.path(pack) != null && langByCode(lang.name)?.pack == pack) {
      _startAfter = null;
      if (rec.txState == TxState.none) unawaited(tx.start(rec, lang));
    } else if (pack != null && (Packs.instance.failed.contains(pack) || langByCode(lang.name)?.pack != pack)) {
      _startAfter = null;
    }
    setState(() {});
  }

  Future<void> _pickLang() async {
    final l = await showLanguageSheet(context, current: lang);
    if (l != null && mounted) {
      setState(() {
        lang = l;
        _userPicked = true;
      });
    }
  }

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(k, style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant)),
        ),
        Expanded(
          child: Text(v, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        ),
      ],
    ),
  );

  // UI --------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([lib, tx]),
      builder: (context, _) {
        final done = rec.txState == TxState.done;
        return Scaffold(
          appBar: AppBar(
            title: GestureDetector(
              onTap: () => _more('rename'),
              child: Text(
                rec.title,
                textDirection: contentDir(rec.title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            actions: [
              if (done)
                IconButton(
                  key: const Key('rec_search'),
                  tooltip: t.searchInRec,
                  icon: Icon(searching ? Icons.search_off_rounded : Icons.search_rounded),
                  onPressed: () => setState(() {
                    searching = !searching;
                    selecting = false;
                    if (!searching) query.clear();
                  }),
                ),
              IconButton(
                key: const Key('rec_export'),
                tooltip: t.export,
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: _export,
              ),
              PopupMenuButton<String>(
                key: const Key('rec_more'),
                onSelected: _more,
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'info', child: Text(t.info)),
                  PopupMenuItem(value: 'rename', child: Text(t.rename)),
                  if (done)
                    PopupMenuItem(
                      key: const Key('more_retranscribe'),
                      value: 'retranscribe',
                      child: Text(t.retranscribe),
                    ),
                  PopupMenuItem(
                    key: const Key('more_delete'),
                    value: 'delete',
                    child: Text(t.delete, style: const TextStyle(color: AppColors.danger)),
                  ),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              if (!_bannerHidden && (rec.interrupted || rec.recovered)) _banner(),
              if (searching) _searchBar(),
              Expanded(child: _body()),
              if (selecting) _selectionBar(),
              PlayerBar(markers: rec.markers),
            ],
          ),
        );
      },
    );
  }

  Widget _banner() => Container(
    margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
    padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
    decoration: BoxDecoration(
      color: AppColors.warning.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        const Icon(Icons.info_outline_rounded, color: Color(0xFFB36B00)),
        const SizedBox(width: 10),
        Expanded(child: Text(rec.recovered ? t.recoveredNote : t.interruptedNote, style: context.text.bodySmall)),
        TextButton(
          onPressed: () async {
            setState(() => _bannerHidden = true);
            rec
              ..interrupted = false
              ..recovered = false;
            await lib.save(rec);
          },
          child: Text(t.dismiss),
        ),
      ],
    ),
  );

  Widget _searchBar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
    child: Row(
      children: [
        Expanded(
          child: SearchBox(key: const Key('rec_search_field'), controller: query, hint: t.searchInRec),
        ),
        const SizedBox(width: 6),
        Text(
          matches.isEmpty ? (query.text.trim().isEmpty ? '' : t.noMatch) : t.matchOf(current + 1, matches.length),
          style: context.text.labelLarge,
        ),
        IconButton(
          key: const Key('rec_search_prev'),
          onPressed: matches.isEmpty ? null : () => _step(-1),
          icon: const Icon(Icons.keyboard_arrow_up_rounded),
        ),
        IconButton(
          key: const Key('rec_search_next'),
          onPressed: matches.isEmpty ? null : () => _step(1),
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
        ),
      ],
    ),
  );

  Widget _selectionBar() {
    final r = selRange;
    final n = selA == null ? 0 : ((selB ?? selA!) - selA! + 1);
    return Container(
      color: context.cardColor,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            r == null ? t.rangeHint : t.rangeLabel(clock(r.$1), clock(r.$2), n),
            key: const Key('range_label'),
            style: context.text.titleSmall,
            textAlign: TextAlign.center,
          ),
          if (selB == null && selA != null)
            Text(
              t.rangeHint,
              textAlign: TextAlign.center,
              style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('range_cancel'),
                  onPressed: () => setState(() {
                    selecting = false;
                    selA = selB = null;
                  }),
                  child: Text(t.cancel),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  key: const Key('range_export'),
                  onPressed: r == null ? null : _exportRange,
                  icon: const Icon(Icons.ios_share_rounded),
                  label: Text(t.exportRange),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final rows = _rows();
    final header = _statusPanel();
    if (rows.isEmpty) {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [?header]);
    }
    final active = activeIndex();
    final q = query.text.trim();
    final offset = header == null ? 0 : 1;
    return NotificationListener<UserScrollNotification>(
      onNotification: (_) {
        _userScrolledAt = DateTime.now();
        return false;
      },
      child: ScrollablePositionedList.builder(
        key: const Key('transcript_list'),
        itemScrollController: items,
        itemPositionsListener: positions,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
        itemCount: rows.length + offset,
        itemBuilder: (context, i) {
          if (i < offset) return Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 8), child: header);
          final row = rows[i - offset];
          if (row.marker != null) return _markerRow(row.marker!, row.markerIndex);
          final s = row.seg!;
          final idx = row.segIndex;
          final prev = idx > 0 ? segs[idx - 1] : null;
          final inSel = selecting && selA != null && idx >= selA! && idx <= (selB ?? selA!);
          return SegmentTile(
            key: Key('seg_$idx'),
            seg: s,
            index: idx,
            showSpeaker: s.speaker != null && s.speaker != prev?.speaker,
            speaker: s.speaker == null ? '' : speakerName(rec, s.speaker, t.speakerN),
            active: idx == active,
            selected: inSel,
            query: searching ? q : '',
            currentMatch: searching && matches.isNotEmpty && matches[current] == idx,
            onTap: selecting ? () => tapSelect(idx) : () => _seek(s),
            onMore: rec.txState == TxState.done && !selecting ? () => _segmentMenu(s, idx) : null,
          );
        },
      ),
    );
  }

  Widget _markerRow(Marker m, int i) => InkWell(
    key: Key('marker_$i'),
    onTap: () => player.seek(m.ms, play: true),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.flag_rounded, size: 18, color: AppColors.brand),
          const SizedBox(width: 8),
          Text(
            '${m.label.isEmpty ? t.markerN(i + 1) : m.label} · ${clock(m.ms)}',
            style: context.text.labelLarge?.copyWith(color: AppColors.brand),
          ),
          const SizedBox(width: 8),
          const Expanded(child: Divider()),
        ],
      ),
    ),
  );

  /// Card above the transcript: start / progress / paused / failed.
  Widget? _statusPanel() {
    switch (rec.txState) {
      case TxState.done:
        return null;
      case TxState.none:
        return _startPanel();
      case TxState.queued:
        return AppCard(child: Text(t.waiting, style: context.text.bodyLarge));
      case TxState.running:
        return _runningPanel();
      case TxState.paused:
        return _pausedPanel();
      case TxState.failed:
        return AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                rec.txError == 'model' ? t.modelMissing : t.txFailed,
                style: context.text.titleMedium?.copyWith(color: AppColors.danger),
              ),
              const SizedBox(height: 12),
              FilledButton(key: const Key('tx_retry'), onPressed: () => tx.resume(rec), child: Text(t.retry)),
            ],
          ),
        );
    }
  }

  bool get _basic => lang == TxLang.vi || lang == TxLang.en || lang == TxLang.auto;

  /// The start button, or the language download when its pack isn't on the phone yet.
  List<Widget> _startButton(int mins) {
    final packs = Packs.instance;
    final l = langByCode(lang.name);
    final muted = context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant);
    if (lang != TxLang.auto && l != null && packs.path(l.pack) == null) {
      final p = packs.progress[l.pack];
      return [
        if (p == null)
          GradientButton(
            key: const Key('tx_download'),
            label: t.downloadLang(packSize(l.pack)),
            icon: Icons.download_rounded,
            onTap: () {
              HapticFeedback.mediumImpact();
              packs.download(l.pack);
            },
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  t.downloadingLang((p * 100).floor()),
                  key: const Key('tx_download_label'),
                  style: context.text.titleSmall,
                ),
              ),
              TextButton(
                key: const Key('tx_download_cancel'),
                onPressed: () => packs.cancel(l.pack),
                child: Text(t.cancel),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: p, minHeight: 10),
          ),
        ],
        if (packs.failed.contains(l.pack)) ...[
          const SizedBox(height: 8),
          Text(
            t.downloadFailed,
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(color: AppColors.danger),
          ),
        ],
        const SizedBox(height: 10),
        Text(t.langPackNote(packSize(l.pack)), textAlign: TextAlign.center, style: muted),
        if (l.pack != lang.name && (packsLangs[l.pack]?.length ?? 0) > 1) ...[
          const SizedBox(height: 4),
          Text(
            t.langsInPack(packsLangs[l.pack]!.map((c) => langLabel(TxLang(c))).join(', ')),
            textAlign: TextAlign.center,
            style: muted,
          ),
        ],
      ];
    }
    return [
      GradientButton(
        key: const Key('tx_start'),
        label: _checking ? t.checkingLang : t.startTranscribe,
        icon: _checking ? Icons.hearing_rounded : Icons.notes_rounded,
        onTap: _checking ? null : _transcribe,
      ),
      const SizedBox(height: 10),
      Text(
        t.estimate(mins <= 1 ? t.lessThanMinute : t.minutes(mins)),
        textAlign: TextAlign.center,
        style: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      Text(t.txOfflineNote, textAlign: TextAlign.center, style: muted),
    ];
  }

  Widget _startPanel() {
    final mins = (rec.durationMs / 60000 * kRtf + 0.4).ceil();
    return AppCard(
      key: const Key('tx_panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.chooseLang, style: context.text.titleMedium),
          if (_listening || (_detected != null && _detected == lang.name)) ...[
            const SizedBox(height: 4),
            Row(
              key: const Key('tx_detected'),
              children: [
                Icon(
                  _listening ? Icons.hearing_rounded : Icons.auto_awesome_rounded,
                  size: 16,
                  color: context.colors.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _listening ? t.listeningLang : t.heardLang(langLabel(TxLang(_detected!))),
                    style: context.text.bodySmall?.copyWith(color: context.colors.primary, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          SegmentedButton<TxLang>(
            showSelectedIcon: false,
            emptySelectionAllowed: true,
            segments: [
              ButtonSegment(
                value: TxLang.vi,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(t.langVi, key: const Key('tx_lang_vi'), maxLines: 1),
                ),
              ),
              ButtonSegment(
                value: TxLang.en,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(t.langEn, key: const Key('tx_lang_en'), maxLines: 1),
                ),
              ),
              ButtonSegment(
                value: TxLang.auto,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(t.langAuto, key: const Key('tx_lang_auto'), maxLines: 1),
                ),
              ),
            ],
            selected: {if (_basic) lang},
            onSelectionChanged: (v) {
              if (v.isEmpty) return;
              HapticFeedback.selectionClick();
              setState(() {
                lang = v.first;
                _userPicked = true;
              });
            },
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('tx_lang_more'),
            onPressed: _pickLang,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              backgroundColor: _basic ? null : context.colors.primary.withValues(alpha: 0.10),
              side: BorderSide(color: _basic ? context.colors.outlineVariant : context.colors.primary, width: 1.2),
            ),
            icon: Icon(_basic ? Icons.language_rounded : Icons.check_rounded, size: 20),
            label: Text(
              _basic ? t.moreLangs : langLabel(lang),
              key: const Key('tx_lang_more_label'),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (lang == TxLang.auto) ...[
            const SizedBox(height: 6),
            Text(t.langAutoNote, style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant)),
          ],
          if (langByCode(lang.name)?.beta == true) ...[
            const SizedBox(height: 6),
            Text(t.langBetaNote, style: context.text.bodySmall?.copyWith(color: AppColors.warning)),
          ],
          const SizedBox(height: 16),
          ..._startButton(mins),
          if (!PurchaseService.instance.isPro && rec.source != Source.sample) ...[
            const SizedBox(height: 8),
            Text(
              t.freeTrialNote,
              textAlign: TextAlign.center,
              style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _runningPanel() {
    final loading = tx.isActive(rec) && tx.stage == 'loading';
    final pct = (rec.txProgress * 100).floor();
    final eta = tx.eta(rec);
    final active = tx.isActive(rec);
    return AppCard(
      key: const Key('tx_running'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  loading ? t.loadingModel : (active ? t.transcribing(pct) : t.stPaused(pct)),
                  key: const Key('tx_progress_label'),
                  style: context.text.titleMedium,
                ),
              ),
              TextButton.icon(
                key: const Key('tx_cancel'),
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  tx.cancel(rec);
                },
                icon: const Icon(Icons.stop_rounded),
                label: Text(t.stop),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: loading ? null : rec.txProgress, minHeight: 10),
          ),
          const SizedBox(height: 8),
          Text(
            eta == null ? t.keepOpen : '${t.etaLeft(_mins(eta))} · ${t.keepOpen}',
            style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  String _mins(Duration d) => d.inSeconds < 60 ? t.lessThanMinute : t.minutes((d.inSeconds / 60).ceil());

  Widget _pausedPanel() {
    final until = tx.savedUntil(rec);
    return AppCard(
      key: const Key('tx_paused'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.savedUntil(clock(until), clock(rec.durationMs)), style: context.text.titleMedium),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: rec.durationMs == 0 ? 0 : until / rec.durationMs,
              minHeight: 10,
              color: AppColors.warning,
            ),
          ),
          const SizedBox(height: 14),
          GradientButton(
            key: const Key('tx_continue'),
            label: t.continueTx,
            icon: Icons.play_arrow_rounded,
            onTap: () {
              HapticFeedback.mediumImpact();
              tx.resume(rec);
            },
          ),
          TextButton(key: const Key('tx_discard'), onPressed: () => tx.discard(rec), child: Text(t.discardTx)),
        ],
      ),
    );
  }
}

/// Measured on the iPhone 12 (Zipformer VI / Apple EN / Detect): processing time / audio time is 0.04–0.06;
/// rounded up so the estimate covers the first-run model load and slower phones.
const kRtf = 0.06;

Color speakerColor(String key) {
  const c = [Color(0xFF4338CA), Color(0xFF0E9F6E), Color(0xFFD97706), Color(0xFFDB2777), Color(0xFF0891B2)];
  return c[(int.tryParse(key) ?? key.hashCode) % c.length];
}

class SegmentTile extends StatelessWidget {
  const SegmentTile({
    super.key,
    required this.seg,
    required this.index,
    required this.showSpeaker,
    required this.speaker,
    required this.active,
    required this.selected,
    required this.query,
    required this.currentMatch,
    required this.onTap,
    this.onMore,
  });
  final Segment seg;
  final int index;
  final bool showSpeaker;
  final String speaker;
  final bool active;
  final bool selected;
  final String query;
  final bool currentMatch;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? AppColors.selection
        : (active ? AppColors.playing : (seg.starred ? AppColors.highlight.withValues(alpha: 0.5) : null));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: bg ?? Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          onLongPress: onMore,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 58,
                  child: Text(
                    clock(seg.t0),
                    style: context.text.labelMedium?.copyWith(
                      color: active ? AppColors.brand : context.colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showSpeaker)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            speaker,
                            style: context.text.labelLarge?.copyWith(color: speakerColor(seg.speaker ?? '1')),
                          ),
                        ),
                      Text.rich(
                        textDirection: contentDir(seg.text),
                        TextSpan(
                          style: context.text.bodyLarge?.copyWith(height: 1.35),
                          children: [
                            ...(query.isEmpty
                                ? [TextSpan(text: seg.text)]
                                : highlightSpans(seg.text, query, context, current: currentMatch ? 0 : null)),
                            if (seg.edited)
                              TextSpan(
                                text: '  ${t.edited}',
                                style: context.text.labelSmall?.copyWith(color: context.colors.onSurfaceVariant),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (seg.starred) const Icon(Icons.star_rounded, size: 18, color: AppColors.gold),
                if (onMore != null)
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: IconButton(
                      key: Key('seg_more_$index'),
                      icon: Icon(Icons.more_horiz_rounded, color: context.colors.onSurfaceVariant),
                      onPressed: onMore,
                    ),
                  )
                else
                  const SizedBox(width: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
