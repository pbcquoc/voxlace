import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n.dart';
import '../models/recording.dart';
import 'media.dart';

/// All recordings on the device. Each lives in `Documents/recordings/<id>/`:
///   meta.json        Recording
///   `audio.<ext>`    the audio (imported files keep their original bytes)
///   rec.caf          while recording (PCM, survives the app being killed); becomes audio.m4a on stop
///   partial.jsonl    chunks written by the engine while transcribing (resume point)
///   transcript.json  final, editable transcript
class Library extends ChangeNotifier {
  Library._();
  static final instance = Library._();

  late Directory root;
  final List<Recording> items = [];
  final Map<String, List<Segment>> _segs = {};

  /// Bumped on every transcript change (search results listen to it).
  int revision = 0;

  Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    root = Directory('${docs.path}/recordings')..createSync(recursive: true);
    items.clear();
    _segs.clear();
    for (final d in root.listSync().whereType<Directory>()) {
      final meta = File('${d.path}/meta.json');
      if (!meta.existsSync()) continue;
      try {
        final r = Recording.fromJson(jsonDecode(meta.readAsStringSync()) as Map<String, dynamic>);
        items.add(r);
        final tf = File('${d.path}/transcript.json');
        if (tf.existsSync()) _segs[r.id] = _decodeSegs(tf.readAsStringSync());
      } catch (e) {
        debugPrint('skip ${d.path}: $e');
      }
    }
    await _recover();
    await _installSamples();
    _sort();
    notifyListeners();
  }

  List<Segment> _decodeSegs(String s) => [
    for (final j in (jsonDecode(s) as Map<String, dynamic>)['segments'] as List)
      Segment.fromJson(Map<String, dynamic>.from(j as Map)),
  ];

  void _sort() => items.sort((a, b) => b.created.compareTo(a.created));

  /// After the app was killed: finish half-made recordings and mark interrupted transcriptions as paused.
  Future<void> _recover() async {
    for (final r in items) {
      final caf = File('${dir(r.id).path}/rec.caf');
      if (caf.existsSync() && !File(audioPath(r)).existsSync()) {
        try {
          await finishRecording(r, recovered: true);
        } catch (e) {
          // Keep the CAF itself as the audio if it can't be converted.
          r
            ..audioFile = 'rec.caf'
            ..ext = 'caf'
            ..recovered = true;
          await save(r);
        }
      }
      if (r.txState == TxState.running || r.txState == TxState.queued) {
        r.txState = TxState.paused;
        await save(r);
      }
    }
  }

  Directory dir(String id) => Directory('${root.path}/$id');
  String audioPath(Recording r) => '${dir(r.id).path}/${r.audioFile}';
  String partialPath(Recording r) => '${dir(r.id).path}/partial.jsonl';
  String cafPath(Recording r) => '${dir(r.id).path}/rec.caf';

  Recording? byId(String id) {
    for (final r in items) {
      if (r.id == id) return r;
    }
    return null;
  }

  List<Segment> segments(String id) => _segs[id] ?? const [];

  static String newId() {
    final rnd = Random();
    return '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${rnd.nextInt(1 << 20).toRadixString(36)}';
  }

  Future<void> save(Recording r) async {
    final d = dir(r.id)..createSync(recursive: true);
    final tmp = File('${d.path}/meta.json.tmp');
    await tmp.writeAsString(jsonEncode(r.toJson()), flush: true);
    await tmp.rename('${d.path}/meta.json');
    notifyListeners();
  }

  Future<void> saveSegments(Recording r, List<Segment> segs) async {
    _segs[r.id] = segs;
    final d = dir(r.id)..createSync(recursive: true);
    final tmp = File('${d.path}/transcript.json.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'segments': [for (final s in segs) s.toJson()],
      }),
      flush: true,
    );
    await tmp.rename('${d.path}/transcript.json');
    revision++;
    notifyListeners();
  }

  /// Creates the folder for a new in-app recording (audio goes to rec.caf first).
  Future<Recording> newRecording() async {
    final now = DateTime.now();
    final r = Recording(id: newId(), title: t.recordingTitle(now), created: now, audioFile: 'audio.m4a', ext: 'm4a');
    dir(r.id).createSync(recursive: true);
    items.insert(0, r);
    await save(r);
    return r;
  }

  /// rec.caf -> audio.m4a. Deletes the CAF only once the m4a exists.
  Future<void> finishRecording(Recording r, {bool recovered = false}) async {
    final caf = cafPath(r);
    final m4a = '${dir(r.id).path}/audio.m4a';
    await Media.finalize(caf, m4a);
    final p = await Media.probe(m4a);
    r
      ..audioFile = 'audio.m4a'
      ..ext = 'm4a'
      ..durationMs = p.ms
      ..codec = p.codec
      ..sampleRate = p.sampleRate
      ..channels = p.channels
      ..bytes = p.bytes
      ..recovered = recovered || r.recovered;
    File(caf).deleteSync();
    await save(r);
  }

  /// Copies an audio file into the library unchanged and reads its duration and format.
  Future<Recording> importFile(String path, String name, String ext) async {
    final p = await Media.probe(path);
    final id = newId();
    final e = ext.toLowerCase();
    final r = Recording(
      id: id,
      title: name,
      origName: '$name.$e',
      created: DateTime.now(),
      audioFile: 'audio.$e',
      source: Source.imported,
      ext: e,
      durationMs: p.ms,
      codec: p.codec,
      sampleRate: p.sampleRate,
      channels: p.channels,
      bytes: p.bytes,
    );
    dir(id).createSync(recursive: true);
    await File(path).copy(audioPath(r));
    try {
      File(path).deleteSync();
    } catch (_) {}
    items.insert(0, r);
    await save(r);
    return r;
  }

  Future<void> delete(Recording r) async {
    items.remove(r);
    _segs.remove(r.id);
    final d = dir(r.id);
    if (d.existsSync()) d.deleteSync(recursive: true);
    revision++;
    notifyListeners();
  }

  /// Number of the user's own recordings that have (or had) a transcript started.
  bool get freeUsed => items.any((r) => r.free);

  /// UI tests: removes every recording (samples come back on the next init).
  Future<void> wipe() async {
    if (root.existsSync()) root.deleteSync(recursive: true);
    await init();
  }

  // Samples ---------------------------------------------------------------

  static const _samplesKey = 'samples_v1';

  /// Two short samples (Vietnamese and English) with ready transcripts, so the app is useful before any purchase.
  Future<void> _installSamples() async {
    final flag = File('${root.path}/.$_samplesKey');
    if (flag.existsSync()) return;
    for (final s in const ['sample_vi', 'sample_en']) {
      try {
        final meta = jsonDecode(await rootBundle.loadString('assets/samples/$s.json')) as Map<String, dynamic>;
        final audio = await rootBundle.load('assets/samples/$s.m4a');
        final r = Recording(
          id: s,
          title: s == 'sample_vi' ? t.sampleTitleVi : t.sampleTitleEn,
          created: DateTime.parse(meta['created'] as String),
          audioFile: 'audio.m4a',
          source: Source.sample,
          ext: 'm4a',
          codec: 'AAC',
          durationMs: meta['durationMs'] as int,
          sampleRate: 44100,
          channels: 1,
          bytes: audio.lengthInBytes,
          txState: TxState.done,
          txLang: s == 'sample_vi' ? TxLang.vi : TxLang.en,
          markers: [for (final m in meta['markers'] as List) Marker.fromJson(Map<String, dynamic>.from(m as Map))],
        );
        dir(r.id).createSync(recursive: true);
        await File(audioPath(r)).writeAsBytes(audio.buffer.asUint8List(), flush: true);
        final segs = [for (final j in meta['segments'] as List) Segment.fromJson(Map<String, dynamic>.from(j as Map))];
        await saveSegments(r, segs);
        items.removeWhere((x) => x.id == r.id);
        items.add(r);
        await save(r);
      } catch (e) {
        debugPrint('sample $s: $e');
      }
    }
    flag.writeAsStringSync('1');
  }

  /// Re-adds the samples (Settings → Restore samples).
  Future<void> reinstallSamples() async {
    final flag = File('${root.path}/.$_samplesKey');
    if (flag.existsSync()) flag.deleteSync();
    await _installSamples();
    _sort();
    notifyListeners();
  }
}
