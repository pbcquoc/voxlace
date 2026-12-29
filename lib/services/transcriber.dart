import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../models/recording.dart';
import 'asr.dart';
import 'languages.dart';
import 'library.dart';
import 'packs.dart';

/// Runs transcription jobs one at a time on the native engine and keeps the library in sync.
///
/// Progress is durable: the engine appends every finished ~2 min chunk to the recording's partial.jsonl, so
/// cancelling, going to the background or iOS killing the app only loses the chunk in progress. Going to the
/// background pauses the job; it continues by itself on return. After a kill,
/// the recording shows as paused and the user taps Continue.
class Transcriber extends ChangeNotifier {
  Transcriber._();
  static final instance = Transcriber._();

  final _queue = <String>[];
  String? activeId;

  /// 'loading' while the model loads, then 'running'.
  String stage = '';

  /// Segments from finished chunks of the active job (shown live).
  final Map<String, List<Segment>> live = {};
  StreamSubscription<Map<String, dynamic>>? _sub;
  AppLifecycleListener? _life;
  final Set<String> _resumeOnForeground = {};
  DateTime? _startedAt;
  double _startedProgress = 0;

  /// Set by tests to make chunks short (so a kill test doesn't have to wait 2 minutes).
  double chunkSec = 120;

  /// Language code -> pack file for a job ('auto': Vietnamese and English). Empty if a pack is missing.
  /// Language code -> pack path for a job. Auto: Vietnamese, English and every language whose pack is on the
  /// phone (built in or downloaded), in [languages] order (of spelling variants tinylid takes the first).
  Map<String, String> packsFor(TxLang lang) {
    final p = Packs.instance;
    final codes = lang == TxLang.auto
        ? [
            'vi',
            'en',
            for (final l in languages)
              if (l.code != 'vi' && l.code != 'en' && p.path(l.pack) != null) l.code,
          ]
        : [lang.name];
    final out = <String, String>{};
    for (final c in codes) {
      final path = switch (langByCode(c)) {
        final l? => p.path(l.pack),
        null => null,
      };
      if (path == null) return {};
      out[c] = path;
    }
    return out;
  }

  void init() {
    _sub ??= Asr.instance.events.listen(_onEvent);
    _life ??= AppLifecycleListener(onResume: _onResume);
  }

  bool isActive(Recording r) => activeId == r.id;
  bool isQueued(Recording r) => _queue.contains(r.id);

  /// Estimated remaining time of the active job, from the speed so far.
  Duration? eta(Recording r) {
    if (activeId != r.id || _startedAt == null || stage != 'running') return null;
    final done = r.txProgress - _startedProgress;
    final el = DateTime.now().difference(_startedAt!);
    if (done < 0.02 || el.inSeconds < 15) return null;
    return Duration(milliseconds: (el.inMilliseconds / done * (1 - r.txProgress)).round());
  }

  Future<void> start(Recording r, TxLang lang) async {
    init();
    final lib = Library.instance;
    if (r.txLang != lang && File(lib.partialPath(r)).existsSync()) File(lib.partialPath(r)).deleteSync();
    r
      ..txLang = lang
      ..txState = TxState.queued
      ..txError = null;
    if (r.source != Source.sample && !r.free && !_anyFree()) r.free = true;
    await lib.save(r);
    if (!_queue.contains(r.id) && activeId != r.id) _queue.add(r.id);
    live[r.id] = _readPartial(r);
    notifyListeners();
    await _pump();
  }

  bool _anyFree() => Library.instance.items.any((x) => x.free);

  /// Continues a paused job from its saved chunks.
  Future<void> resume(Recording r) => start(r, r.txLang);

  Future<void> cancel(Recording r) async {
    if (activeId == r.id) {
      await Asr.instance.cancel();
      return; // state changes on the 'cancelled' event
    }
    _queue.remove(r.id);
    r.txState = _readPartial(r).isEmpty ? TxState.none : TxState.paused;
    await Library.instance.save(r);
    notifyListeners();
  }

  /// Throws away the partial transcript.
  Future<void> discard(Recording r) async {
    final f = File(Library.instance.partialPath(r));
    if (f.existsSync()) f.deleteSync();
    live.remove(r.id);
    r
      ..txState = TxState.none
      ..txProgress = 0;
    await Library.instance.save(r);
    notifyListeners();
  }

  Future<void> _pump() async {
    if (activeId != null || _queue.isEmpty) return;
    final lib = Library.instance;
    final id = _queue.removeAt(0);
    final r = lib.byId(id);
    if (r == null) return _pump();
    final packs = packsFor(r.txLang);
    if (packs.isEmpty || Packs.instance.vad.isEmpty) {
      r
        ..txState = TxState.failed
        ..txError = 'model';
      await lib.save(r);
      notifyListeners();
      return _pump();
    }
    activeId = id;
    stage = 'loading';
    r.txState = TxState.running;
    await lib.save(r);
    _startedAt = DateTime.now();
    _startedProgress = r.txProgress;
    notifyListeners();
    try {
      await Asr.instance.start(
        job: id,
        audio: lib.audioPath(r),
        partial: lib.partialPath(r),
        lang: r.txLang.name,
        packs: packs,
        vad: Packs.instance.vad,
        lid: Packs.instance.lid,
        chunkSec: r.txLang == TxLang.auto ? 30 : chunkSec,
      );
    } catch (e) {
      activeId = null;
      r
        ..txState = TxState.failed
        ..txError = '$e';
      await lib.save(r);
      notifyListeners();
    }
  }

  List<Segment> _readPartial(Recording r) {
    final f = File(Library.instance.partialPath(r));
    if (!f.existsSync()) return [];
    final out = <Segment>[];
    for (final line in f.readAsLinesSync()) {
      if (line.trim().isEmpty) continue;
      try {
        final c = jsonDecode(line) as Map<String, dynamic>;
        for (final s in c['segs'] as List) {
          final l = s as List;
          out.add(
            Segment(
              t0: (l[0] as num).toInt(),
              t1: (l[1] as num).toInt(),
              text: l[2] as String,
              p: (l[3] as num).toDouble(),
              lang: c['lang'] as String? ?? '',
            ),
          );
        }
      } catch (_) {
        // A line torn by a kill: the engine redoes that chunk.
      }
    }
    return out;
  }

  /// Saved chunks end here (ms).
  int savedUntil(Recording r) {
    final f = File(Library.instance.partialPath(r));
    if (!f.existsSync()) return 0;
    var end = 0;
    for (final line in f.readAsLinesSync()) {
      try {
        final e = ((jsonDecode(line) as Map<String, dynamic>)['end'] as num).toInt();
        if (e > end) end = e;
      } catch (_) {}
    }
    return end;
  }

  Future<void> _onEvent(Map<String, dynamic> e) async {
    final lib = Library.instance;
    final r = lib.byId(e['job'] as String? ?? '');
    if (r == null) return;
    switch (e['type']) {
      case 'loaded':
        stage = 'running';
        _startedAt = DateTime.now();
        _startedProgress = r.txProgress;
      case 'progress':
        r.txProgress = (e['value'] as num).toDouble();
      case 'chunk':
        r.txProgress = (e['value'] as num).toDouble();
        live[r.id] = _readPartial(r);
        await lib.save(r);
      case 'done':
        final segs = _readPartial(r);
        await lib.saveSegments(r, segs);
        r
          ..txState = TxState.done
          ..txProgress = 1;
        await lib.save(r);
        final f = File(lib.partialPath(r));
        if (f.existsSync()) f.deleteSync();
        live.remove(r.id);
        HapticFeedback.mediumImpact();
        _finish();
      case 'cancelled':
        r.txState = TxState.paused;
        await lib.save(r);
        _finish();
      case 'interrupted':
        r.txState = TxState.paused;
        _resumeOnForeground.add(r.id);
        await lib.save(r);
        _finish();
      case 'error':
        r
          ..txState = TxState.failed
          ..txError = e['message'] as String?;
        await lib.save(r);
        _finish();
    }
    notifyListeners();
  }

  void _finish() {
    activeId = null;
    stage = '';
    _startedAt = null;
    _pump();
  }

  void _onResume() {
    final ids = _resumeOnForeground.toList();
    _resumeOnForeground.clear();
    for (final id in ids) {
      final r = Library.instance.byId(id);
      if (r != null && r.txState == TxState.paused) start(r, r.txLang);
    }
  }
}
