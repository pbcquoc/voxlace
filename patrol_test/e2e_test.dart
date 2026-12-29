// Acceptance tests 1 and 4, end to end on the phone in Airplane Mode:
// two ~45 min recordings (Vietnamese, English) -> transcribe -> search a target sentence -> play from the hit ->
// edit -> the edit is searchable -> export TXT + SRT -> export a clip with its text.
//
// Fixtures (tool/e2e.sh pushes them): Library/bench/{vi45,en45}.m4a and targets.json:
//   [{"audio": "vi45.m4a", "lang": "vi", "query": "...", "t": <reference speech start, s>, "edit": [from, to]}]
// Results: Library/test/e2e.txt; exports: Library/test/out (checked on the Mac by tool/e2e.sh).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:patrol/patrol.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/models/recording.dart';
import 'package:voxlace/screens/export_sheet.dart';
import 'package:voxlace/screens/home_screen.dart';
import 'package:voxlace/services/asr.dart';
import 'package:voxlace/services/library.dart';
import 'package:voxlace/services/media.dart';
import 'package:voxlace/services/player.dart';
import 'package:voxlace/services/purchase_service.dart';
import 'package:voxlace/services/search.dart';
import 'package:voxlace/services/text.dart';

import 'common.dart';

const _only = String.fromEnvironment('E2E_ONLY'); // e.g. "vi45.m4a" to run one file
const _online = bool.fromEnvironment('E2E_ONLINE'); // dry run of the flow on a short file, no Airplane Mode

void main() {
  patrolTest('offline end to end', timeout: const Timeout(Duration(hours: 3)), ($) async {
    final out = await Results.open('e2e.txt');
    final lib0 = await getLibraryDirectory();
    final targets = (jsonDecode(File('${lib0.path}/bench/targets.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .where((x) => _only.isEmpty || x['audio'] == _only)
        .toList();
    await bootstrap();
    // Two own recordings: the free tier transcribes one, so the run is Pro (purchases are tested in ux_test/demo).
    PurchaseService.instance.debugSetPro(true);
    await Library.instance.wipe();
    await $.pumpWidget(const VoxlaceApp());
    await settle($);
    final exports = await outDir();
    ExportSheet.testOutDir = exports.path;

    // Airplane Mode is switched on by hand before the run (the phone stays on the USB cable; Patrol can't reach the
    // toggle in this phone's Control Center). The test only proves the network is gone.
    // iOS must verify the freshly installed runner online, so Airplane Mode goes on after launch: wait for it.
    out.log('waiting for Airplane Mode');
    var offline = false;
    final wait = Stopwatch()..start();
    while (!_online && !offline && wait.elapsed < const Duration(minutes: 30)) {
      try {
        final c = HttpClient()..connectionTimeout = const Duration(seconds: 5);
        final rq = await c.getUrl(Uri.parse('https://www.apple.com/library/test/success.html'));
        await (await rq.close()).drain<void>();
        c.close(force: true);
        await Future<void>.delayed(const Duration(seconds: 5));
      } catch (e) {
        offline = true;
        out.log('network: offline confirmed (${e.runtimeType}) after ${wait.elapsed.inSeconds} s');
      }
    }
    expect(offline || _online, isTrue, reason: 'turn on Airplane Mode (Wi-Fi off) before the run');

    final home = $.tester.state<HomeScreenState>(find.byType(HomeScreen, skipOffstage: false));
    for (final tg in targets) {
      final name = tg['audio'] as String;
      final lang = TxLang(tg['lang'] as String);
      final tmp = '${Directory.systemTemp.path}/$name';
      File(await fixture(name)).copySync(tmp);
      final r = await Library.instance.importFile(
        tmp,
        name.startsWith('vi') ? 'Bài đọc 45 phút' : '45 min reading',
        'm4a',
      );
      out.log('[$name] imported: ${clock(r.durationMs)} ${r.formatLabel} ${r.bytes} bytes');
      home.openRecording(r);
      await settle($, seconds: 1.5);
      await $(Key('tx_lang_${lang.name}')).tap();
      final sw = Stopwatch()..start();
      await $(#tx_start).tap();
      var peak = 0;
      var lastLog = 0;
      await until(
        $,
        () {
          if (sw.elapsed.inSeconds - lastLog >= 5) {
            lastLog = sw.elapsed.inSeconds;
            Asr.instance.memory().then((m) {
              if (m.footprint > peak) peak = m.footprint;
            });
          }
          return r.txState == TxState.done || r.txState == TxState.failed;
        },
        const Duration(minutes: 75),
        'transcription of $name',
      );
      expect(r.txState, TxState.done, reason: r.txError);
      final segs = Library.instance.segments(r.id);
      out.log(
        '[$name] transcribed in ${(sw.elapsed.inSeconds / 60).toStringAsFixed(1)} min '
        '(RTF ${(sw.elapsedMilliseconds / r.durationMs).toStringAsFixed(2)}), ${segs.length} lines, '
        'peak footprint ${peak >> 20} MB',
      );
      await snap($, await shotsDir(clear: false), 'e2e_${name}_done');
      // Keep the engine output (before edits) as a fixture for the UX test.
      final fx = Directory('${lib0.path}/test/fixtures')..createSync(recursive: true);
      File('${fx.path}/${name.split('.').first}.jsonl').writeAsStringSync(
        '${jsonEncode({
          'start': 0,
          'end': r.durationMs,
          'lang': lang.name,
          'segs': [
            for (final x in segs) [x.t0, x.t1, x.text, x.p],
          ],
        })}\n',
      );
      Navigator.of($.tester.element(find.byType(HomeScreen, skipOffstage: false))).popUntil((r) => r.isFirst);
      await settle($);

      // Search from the library, typed without diacritics.
      // The target sentence is searched for with common words from it (typed without diacritics); the first
      // query that matches in this recording counts.
      final queries = [
        for (final x in (tg['query'] is List ? tg['query'] as List : [tg['query']])) fold(x as String),
      ];
      var q = queries.first;
      var hit = <SearchHit>[];
      for (final x in queries) {
        hit = search(x).where((h) => h.rec.id == r.id).toList();
        q = x;
        if (hit.isNotEmpty) break;
      }
      await typeInto($, 'home_search', q);
      await settle($, seconds: 0.6);
      final target = (tg['t'] as num).toDouble() * 1000;
      out.log('[$name] search "$q": ${hit.length} hit(s) in this recording');
      expect(hit, isNotEmpty, reason: 'target sentence not found');
      hit.sort((a, b) => (a.seg.t0 - target).abs().compareTo((b.seg.t0 - target).abs()));
      final h = hit.first;
      out.log('[$name] best hit at ${clock(h.seg.t0)} (reference ${clock(target.round())}): "${h.seg.text}"');
      await snap($, await shotsDir(clear: false), 'e2e_${name}_search');
      final playKey = 'hit_play_${r.id}_${h.index}';
      await $.tester.scrollUntilVisible(find.byKey(Key(playKey)), 200, scrollable: find.byType(Scrollable).last);
      await tapFast($, playKey, seconds: 1.5);
      // Opened from the hit: starts there; tap the line to play from it.
      await until(
        $,
        () => find.byKey(Key('seg_${h.index}')).evaluate().isNotEmpty,
        const Duration(seconds: 6),
        'hit line',
      );
      await settle($, seconds: 0.5);
      await tapFast($, 'seg_${h.index}', seconds: 2.5);
      final pos = PlayerService.instance.ms;
      out.log(
        '[$name] playing from ${clock(h.seg.t0, tenths: true)}: player at ${clock(pos, tenths: true)}, '
        'playing ${PlayerService.instance.playing}, offset from reference ${((h.seg.t0 - target) / 1000).toStringAsFixed(2)} s',
      );
      expect(PlayerService.instance.playing, isTrue);
      expect((pos - h.seg.t0).abs(), lessThan(4000));
      await PlayerService.instance.pause();

      // Edit the line (fix a word), then the edit must be searchable.
      final screen = recScreen($);
      final marker = tg['edit'] as List?;
      final before = h.seg.text;
      final after = marker == null ? '$before Voxlace' : before.replaceFirst(marker[0] as String, marker[1] as String);
      await screen.applyEdit(h.seg, after == before ? '$before Voxlace' : after);
      final probe = (marker == null || after == before) ? 'Voxlace' : marker[1] as String;
      final found = search(probe).where((x) => x.rec.id == r.id && x.index == h.index).isNotEmpty;
      out.log('[$name] edited "$before" -> "${h.seg.text}"; search "$probe" finds it: $found');
      expect(found, isTrue);

      // Export the whole transcript, then a clip from the hit to 3 lines later.
      final txt = await (await _export($, 'export_txt')).readAsString();
      final srt = await (await _export($, 'export_srt')).readAsString();
      out.log(
        '[$name] TXT ${txt.length} chars, SRT ${'-->'.allMatches(srt).length} cues, edit in both: '
        '${txt.contains(h.seg.text) && srt.contains(h.seg.text)}',
      );
      expect(txt.contains(h.seg.text) && srt.contains(h.seg.text), isTrue);
      final last = (h.index + 3).clamp(0, segs.length - 1);
      screen.startSelect(h.index);
      screen.tapSelect(last);
      await settle($, seconds: 0.5);
      await snap($, await shotsDir(clear: false), 'e2e_${name}_range');
      final range = screen.selRange!;
      await tapFast($, 'range_export', seconds: 3);
      await until($, () => ExportSheet.lastFiles.length == 3, const Duration(seconds: 30), 'clip export');
      final clipMs = (await Media.probe(ExportSheet.lastFiles[0].path)).ms;
      out.log(
        '[$name] clip ${clock(range.$1, tenths: true)}–${clock(range.$2, tenths: true)} '
        '(${range.$2 - range.$1} ms) -> m4a $clipMs ms; files ${ExportSheet.lastFiles.map((f) => f.uri.pathSegments.last).join(', ')}',
      );
      expect((clipMs - (range.$2 - range.$1)).abs(), lessThan(150));
      File('${exports.path}/range_$name.txt').writeAsStringSync('${range.$1} ${range.$2}');
      await tapFast($, 'range_cancel');
      Navigator.of($.tester.element(find.byType(HomeScreen, skipOffstage: false))).popUntil((r) => r.isFirst);
      await settle($);
      await typeInto($, 'home_search', '');
      await settle($, seconds: 0.5);
    }
  });
}

Future<File> _export(PatrolIntegrationTester $, String key) async {
  ExportSheet.lastFiles = [];
  await tapFast($, 'rec_export', seconds: 0.8);
  await tapFast($, key, seconds: 1);
  await until($, () => ExportSheet.lastFiles.isNotEmpty, const Duration(seconds: 20), key);
  return ExportSheet.lastFiles.first;
}
