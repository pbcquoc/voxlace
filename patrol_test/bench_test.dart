// On-device ASR benchmark (acceptance test 2). Not a UI test: drives the native engine directly.
//
// tool/bench/run_bench.sh pushes Library/bench/{config.json, <name>.m4a} and Library/models/*.bin, runs this, then
// pulls Library/test/bench/ (one <run>.jsonl transcript + <run>.json stats per run) for tool/bench/score.py.
// config.json: {"runs": [{"id", "audio", "lang", "pack"?, "chunkSec"?, "threads"?}]}
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:patrol/patrol.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/models/recording.dart';
import 'package:voxlace/services/asr.dart';
import 'package:voxlace/services/packs.dart';
import 'package:voxlace/services/transcriber.dart';

void main() {
  patrolTest('asr benchmark', timeout: const Timeout(Duration(hours: 4)), ($) async {
    await bootstrap();
    await $.pumpWidget(const VoxlaceApp());
    final lib = await getLibraryDirectory();
    final out = Directory('${lib.path}/test/bench')..createSync(recursive: true);
    final log = File('${lib.path}/test/results.txt')..writeAsStringSync('');
    void say(String s) => log.writeAsStringSync('$s\n', mode: FileMode.append, flush: true);
    final cfg = jsonDecode(File('${lib.path}/bench/config.json').readAsStringSync()) as Map<String, dynamic>;

    for (final r in (cfg['runs'] as List).cast<Map<String, dynamic>>()) {
      final id = r['id'] as String;
      final partial = File('${out.path}/$id.jsonl');
      final stats = File('${out.path}/$id.json');
      if (stats.existsSync()) {
        say('$id: already done, skipped');
        continue;
      }
      if (r['fresh'] != false && partial.existsSync()) partial.deleteSync();
      var peak = 0;
      int? loadMs;
      final done = Completer<Map<String, dynamic>>();
      final sub = Asr.instance.events.listen((e) {
        if (e['job'] != id) return;
        if (e['mem'] is int && (e['mem'] as int) > peak) peak = e['mem'] as int;
        if (e['type'] == 'loaded') loadMs = e['ms'] as int;
        if (const {'done', 'error', 'cancelled', 'interrupted'}.contains(e['type'])) done.complete(e);
      });
      final memBefore = await Asr.instance.memory();
      final sw = Stopwatch()..start();
      // lang: a tinyasr code or 'auto'; "pack": a pack file in Library/models/tiny (else the bundled / downloaded one).
      final lang = TxLang(r['lang'] as String);
      final packs = r['pack'] != null
          ? {lang.name: '${lib.path}/models/tiny/${r['pack']}'}
          : Transcriber.instance.packsFor(lang);
      await Asr.instance.start(
        job: id,
        audio: '${lib.path}/bench/${r['audio']}',
        partial: partial.path,
        lang: lang.name,
        packs: packs,
        vad: Packs.instance.vad,
        lid: Packs.instance.lid,
        chunkSec: (r['chunkSec'] as num?)?.toDouble() ?? (lang == TxLang.auto ? 30 : 120),
        threads: r['threads'] as int? ?? 2,
      );
      // Keep frames flowing while the native side works.
      while (!done.isCompleted) {
        await $.pump(const Duration(milliseconds: 500));
      }
      final e = await done.future;
      sw.stop();
      await sub.cancel();
      final memAfter = await Asr.instance.memory();
      final s = {
        ...r,
        'result': e['type'],
        'message': e['message'],
        'wallMs': sw.elapsedMilliseconds,
        'asrMs': e['asrMs'],
        'retries': e['retries'],
        'loadMs': loadMs,
        'durationMs': e['durationMs'],
        'peakFootprint': [peak, e['peak'] as int? ?? 0].reduce((a, b) => a > b ? a : b),
        'footprintBefore': memBefore.footprint,
        'availableBefore': memBefore.available,
        'footprintAfter': memAfter.footprint,
        'device': Platform.operatingSystemVersion,
      };
      stats.writeAsStringSync(jsonEncode(s));
      say(
        '$id: ${e['type']} wall ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s, '
        'audio ${((e['durationMs'] as int? ?? 0) / 1000).toStringAsFixed(0)} s, '
        'peak ${(s['peakFootprint'] as int) >> 20} MB ${e['message'] ?? ''}',
      );
      if (r['unload'] != false) await Asr.instance.unload();
    }
  });
}
