// A language that isn't bundled: download its pack from the GitHub mirror (checked by SHA-256), transcribe a short
// Japanese recording with it, then delete the pack in Settings.
// Fixture: Library/bench/ja1.m4a (FLEURS ja_jp test sentences, tool/push_fixtures.sh). Needs internet.
// Results: Library/test/results.txt (timings + the transcript, scored on the Mac against build/ja1.json).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/models/recording.dart';
import 'package:voxlace/screens/home_screen.dart';
import 'package:voxlace/screens/recording_screen.dart';
import 'package:voxlace/services/library.dart';
import 'package:voxlace/services/packs.dart';
import 'package:voxlace/services/purchase_service.dart';

import 'common.dart';

void main() {
  patrolTest('download a language and transcribe with it', timeout: const Timeout(Duration(minutes: 15)), ($) async {
    final out = await Results.open('results.txt');
    final shots = await shotsDir();
    await bootstrap();
    PurchaseService.instance.debugSetPro(true);
    await Library.instance.wipe();
    await Packs.instance.delete('ja'); // start from "not downloaded"
    await $.pumpWidget(const VoxlaceApp());
    await settle($);
    final home = $.tester.state<HomeScreenState>(find.byType(HomeScreen, skipOffstage: false));

    final tmp = '${Directory.systemTemp.path}/ja1.m4a';
    File(await fixture('ja1.m4a')).copySync(tmp);
    final r = await Library.instance.importFile(tmp, '日本語のテスト', 'm4a');
    home.openRecording(r);
    await settle($, seconds: 1.2);

    await tapFast($, 'tx_lang_more', seconds: 1.2);
    await typeInto($, 'lang_search', 'japan');
    await settle($, seconds: 0.6);
    await tapFast($, 'lang_ja', seconds: 1);
    expect(find.byKey(const Key('tx_download')), findsOneWidget);
    expect(find.byKey(const Key('tx_start')), findsNothing);
    await snap($, shots, 'dl_1_needs_download');

    final sw = Stopwatch()..start();
    await tapFast($, 'tx_download', seconds: 1.5);
    await snap($, shots, 'dl_2_downloading');
    await until($, () => !Packs.instance.downloading('ja'), const Duration(minutes: 5), 'download');
    expect(Packs.instance.failed.contains('ja'), isFalse, reason: 'download failed');
    expect(Packs.instance.path('ja'), isNotNull);
    final bytes = File(Packs.instance.path('ja')!).lengthSync();
    out.log('download: ja pack ${bytes >> 20} MB ready in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s');
    await settle($, seconds: 0.6);
    expect(find.byKey(const Key('tx_start')), findsOneWidget);
    await snap($, shots, 'dl_3_ready');

    final tx = Stopwatch()..start();
    await tapFast($, 'tx_start', seconds: 0.5);
    await until($, () => r.txState == TxState.done || r.txState == TxState.failed, const Duration(minutes: 5), 'tx');
    expect(r.txState, TxState.done, reason: r.txError);
    final segs = Library.instance.segments(r.id);
    out.log(
      'transcribe: ${(r.durationMs / 1000).toStringAsFixed(0)} s of Japanese in '
      '${(tx.elapsedMilliseconds / 1000).toStringAsFixed(1)} s, ${segs.length} lines, lang ${r.txLang.name}',
    );
    for (final s in segs) {
      out.log('line\t${s.t0}\t${s.t1}\t${s.text}');
    }
    expect(segs, isNotEmpty);
    expect(
      segs.map((s) => s.text).join().runes.any((c) => c >= 0x3040 && c <= 0x9fff),
      isTrue,
      reason: 'expected Japanese script',
    );
    await settle($, seconds: 1);
    await snap($, shots, 'dl_4_transcript');

    // Settings -> downloaded languages -> delete.
    Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();
    await settle($);
    await tapFast($, 'home_settings', seconds: 1);
    await tapFast($, 'settings_langs', seconds: 1.2);
    await snap($, shots, 'dl_5_settings_list');
    expect(find.byKey(const Key('langpack_ja')), findsOneWidget);
    await tapFast($, 'langpack_delete_ja', seconds: 0.8);
    await tapFast($, 'langpack_delete_ok', seconds: 0.8);
    expect(Packs.instance.path('ja'), isNull);
    expect(find.byKey(const Key('langpack_ja')), findsNothing);
    await snap($, shots, 'dl_6_deleted');
    out.log('delete: ja pack removed, ${Packs.instance.downloaded().length} downloaded packs left');
  });
}
