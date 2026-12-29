// UI walkthrough: visits every screen and saves screenshots to Library/test/shots on the phone
// (tool/device_test.sh pulls them to build/shots). Uses transcripts the engine produced on this phone earlier
// (Library/test/fixtures/*.jsonl) so it doesn't wait for a long transcription.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:voxlace/l10n.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/models/recording.dart';
import 'package:voxlace/screens/export_sheet.dart';
import 'package:voxlace/screens/home_screen.dart';
import 'package:voxlace/screens/paywall_screen.dart';
import 'package:voxlace/screens/recording_screen.dart';
import 'package:voxlace/services/library.dart';
import 'package:voxlace/services/player.dart';
import 'package:voxlace/services/purchase_service.dart';
import 'package:voxlace/services/recorder.dart';
import 'package:voxlace/services/transcriber.dart';

import 'common.dart';

/// `--dart-define=PRO=true` starts as Pro (store screenshots without the lock states).
const _pro = bool.fromEnvironment('PRO');

void main() {
  patrolTest('ux walkthrough screenshots', timeout: const Timeout(Duration(minutes: 20)), ($) async {
    final shots = await shotsDir();
    final out = await Results.open('results.txt');
    await bootstrap();
    await Library.instance.wipe();
    // The walkthrough holds several transcribed recordings of the user's own, which only Pro allows (the free tier
    // transcribes one); the free state is shown on the paywall shot and, with PRO unset, in settings.
    PurchaseService.instance.debugSetPro(true);
    ExportSheet.testOutDir = (await outDir()).path;
    await $.pumpWidget(const VoxlaceApp());
    await settle($, seconds: 1.5);
    final vi = t.vi;
    out.log('lang ${vi ? 'vi' : 'en'}, pro $_pro, size ${$.tester.view.physicalSize}');
    await snap($, shots, '00_home_samples');

    // Two long recordings with transcripts made on this phone.
    final viId = await seedTranscribed(
      vi ? 'Tọa đàm du lịch và thiên nhiên' : 'Talk: travel and nature (VI)',
      'vi45.m4a',
      'vi45.jsonl',
      TxLang.vi,
    );
    final enId = await seedTranscribed(
      vi ? 'Seminar: travel & science (EN)' : 'Seminar: travel & science',
      'en45.m4a',
      'en45.jsonl',
      TxLang.en,
    );
    await settle($);
    await snap($, shots, '01_home');
    final home = $.tester.state<HomeScreenState>(find.byType(HomeScreen));

    // Library-wide search, typed without diacritics.
    final q = vi ? 'cong vien quoc gia' : 'national park';
    await typeInto($, 'home_search', q);
    await settle($, seconds: 0.8);
    out.log('search "$q": ${find.byType(SearchHitCard).evaluate().length} cards visible');
    await snap($, shots, '02_search');
    await typeInto($, 'home_search', '');
    unfocus();
    await settle($, seconds: 0.5);

    // Recording: speakers on the first lines, then play from a line.
    final r = Library.instance.byId(vi ? viId : enId)!;
    home.openRecording(r);
    await settle($, seconds: 1.5);
    final s = recScreen($);
    await s.assignSpeaker(0, '1', following: false);
    await s.assignSpeaker(1, '1', following: false);
    await s.assignSpeaker(2, '2', following: false);
    await s.assignSpeaker(3, '2', following: false);
    await s.assignSpeaker(4, '1', following: false);
    r.speakers['1'] = vi ? 'Lan' : 'Anna';
    r.speakers['2'] = vi ? 'Minh' : 'Ben';
    await Library.instance.save(r);
    final segs = Library.instance.segments(r.id);
    segs[2].starred = true;
    await Library.instance.saveSegments(r, segs);
    r.markers
      ..clear()
      ..add(Marker(segs[3].t0 - 200));
    await Library.instance.save(r);
    await settle($, seconds: 0.5);
    final sw = Stopwatch()..start();
    await tapFast($, 'seg_1', seconds: 0.1);
    await until($, () => PlayerService.instance.playing, const Duration(seconds: 3), 'playing');
    out.log(
      'tap line -> playing in ${sw.elapsedMilliseconds} ms at ${PlayerService.instance.ms} ms (line ${segs[1].t0})',
    );
    await settle($, seconds: 1.5);
    await snap($, shots, '03_transcript');
    await PlayerService.instance.pause();
    await PlayerService.instance.setRate(1.5);
    await settle($, seconds: 0.3);

    // Search inside the recording.
    await tapFast($, 'rec_search');
    await typeInto($, 'rec_search_field', vi ? 'nuoc' : 'water');
    await settle($, seconds: 1);
    out.log('in-recording matches: ${s.matches.length}');
    await snap($, shots, '04_search_in_recording');
    await tapFast($, 'rec_search_next', seconds: 0.8);
    await tapFast($, 'rec_search');
    await PlayerService.instance.setRate(1);

    // Line menu, edit dialog.
    s.items.jumpTo(index: 0);
    await settle($, seconds: 0.4);
    await tapFast($, 'seg_more_2', seconds: 0.8);
    await snap($, shots, '05_line_menu');
    await tapFast($, 'seg_menu_edit', seconds: 0.8);
    await snap($, shots, '06_edit');
    await tapFast($, 'edit_save', seconds: 0.5);

    // Range selection + export sheet.
    s.startSelect(1);
    s.tapSelect(4);
    await settle($, seconds: 0.6);
    await snap($, shots, '07_range');
    await tapFast($, 'range_export', seconds: 3);
    out.log(
      'clip files: ${ExportSheet.lastFiles.map((f) => '${f.uri.pathSegments.last} ${f.lengthSync()}').join(', ')}',
    );
    await tapFast($, 'range_cancel');
    await tapFast($, 'rec_export', seconds: 0.8);
    await snap($, shots, '08_export');
    await tapFast($, 'export_srt', seconds: 2);
    out.log('srt: ${ExportSheet.lastFiles.map((f) => f.uri.pathSegments.last).join(', ')}');
    Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();
    await settle($);

    // Record a few seconds with a marker.
    await tapFast($, 'home_record', seconds: 1);
    if (await $.platform.mobile.isPermissionDialogVisible(timeout: const Duration(seconds: 3))) {
      await $.platform.mobile.grantPermissionWhenInUse();
    }
    final rec = RecorderService.instance;
    await until($, () => rec.state == RecState.recording, const Duration(seconds: 10), 'recording');
    await settle($, seconds: 2.5);
    await tapFast($, 'record_marker', seconds: 1.5);
    await tapFast($, 'record_marker', seconds: 1);
    await snap($, shots, '09_recording');
    await tapFast($, 'record_pause', seconds: 0.8);
    await snap($, shots, '10_recording_paused');
    await tapFast($, 'record_stop', seconds: 0.5);
    await until($, () => find.byType(RecordingScreen).evaluate().isNotEmpty, const Duration(seconds: 20), 'saved');
    await settle($, seconds: 1);
    await snap($, shots, '11_new_recording');
    Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();
    await settle($);

    // Transcription in progress on an import, then stop -> paused with the saved part.
    // 15 min, so the stop lands mid-file (the engine does 30 s in ~1 s).
    final tmp = '${Directory.systemTemp.path}/ux_long.m4a';
    File(await fixture(vi ? 'vi45s.m4a' : 'en45s.m4a')).copySync(tmp);
    final imp = await Library.instance.importFile(tmp, vi ? 'Phỏng vấn chuyên gia' : 'Expert interview', 'm4a');
    home.openRecording(imp);
    await settle($, seconds: 1.2);
    await tapFast($, vi ? 'tx_lang_vi' : 'tx_lang_en', seconds: 0.4);
    await snap($, shots, '12_transcribe_start');
    // The language list (bundled, downloaded, the rest), a search, and a language that needs its pack first.
    await tapFast($, 'tx_lang_more', seconds: 1.2);
    await snap($, shots, '12b_languages');
    await typeInto($, 'lang_search', vi ? 'nhat' : 'japan');
    await settle($, seconds: 0.6);
    await snap($, shots, '12c_language_search');
    await tapFast($, 'lang_ja', seconds: 1);
    await snap($, shots, '12d_language_download');
    await tapFast($, vi ? 'tx_lang_vi' : 'tx_lang_en', seconds: 0.4);
    Transcriber.instance.chunkSec = 30;
    final tx0 = Stopwatch()..start();
    await tapFast($, 'tx_start', seconds: 0.5);
    await until($, () => Transcriber.instance.stage == 'running', const Duration(seconds: 60), 'model loaded');
    out.log('model ready ${tx0.elapsedMilliseconds} ms after tap');
    await until($, () => (Transcriber.instance.live[imp.id] ?? []).length >= 3, const Duration(minutes: 3), 'lines');
    await settle($, seconds: 1);
    await snap($, shots, '13_transcribing');
    await tapFast($, 'tx_cancel', seconds: 0.5);
    await until($, () => imp.txState == TxState.paused, const Duration(seconds: 60), 'paused');
    await settle($, seconds: 0.6);
    await snap($, shots, '14_paused');
    Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();
    await settle($);
    await snap($, shots, '15_home_after');

    // Paywall, settings.
    PurchaseService.instance.debugSetPro(false);
    PaywallScreen.show($.tester.element(find.byType(HomeScreen)));
    await settle($, seconds: 1.2);
    await snap($, shots, '16_paywall');
    await tapFast($, 'paywall_close', seconds: 0.8);
    PurchaseService.instance.debugSetPro(_pro);
    await tapFast($, 'home_settings', seconds: 1);
    await snap($, shots, '17_settings');
    await $.tester.scrollUntilVisible(
      find.byKey(const Key('settings_support')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await settle($, seconds: 0.4);
    await snap($, shots, '18_settings_about');
    out.log('done');
  });
}
