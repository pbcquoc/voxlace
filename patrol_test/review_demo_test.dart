// Screen recordings, captured from the Mac by tool/review_demo.sh.
// DEMO=review  (App Review, Guideline 2.1): iOS home screen -> launch -> transcribe an imported meeting on the device
//              -> tap a line to play -> edit a line -> export a range (clip + text) -> search the library -> record
//              with a marker -> second transcription asks for Pro -> buy it (local StoreKit test session) -> continues.
//              -> another language: download Japanese, transcribe it.
// DEMO=preview (App Store app preview, <= 30 s): search a long recording, play from the hit, select a range, the
//              language list.
// Fixtures: Library/bench/{en5,vi5}.m4a and Library/test/fixtures/{en45,vi45}.jsonl (tool/push_fixtures.sh, e2e).
// Writes wall-clock marks to Library/test/demo_marks.txt for trimming.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voxlace/l10n.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/models/recording.dart';
import 'package:voxlace/screens/export_sheet.dart';
import 'package:voxlace/screens/paywall_screen.dart';
import 'package:voxlace/screens/record_screen.dart';
import 'package:voxlace/screens/recording_screen.dart';
import 'package:voxlace/services/library.dart';
import 'package:voxlace/services/packs.dart';
import 'package:voxlace/services/player.dart';
import 'package:voxlace/services/purchase_service.dart';
import 'package:voxlace/services/transcriber.dart';

import 'common.dart';

const _mode = String.fromEnvironment('DEMO', defaultValue: 'review');
late File _marks;

void main() {
  patrolTest('demo video ($_mode)', timeout: const Timeout(Duration(minutes: 15)), ($) async {
    final test = await testDir();
    _marks = File('${test.path}/demo_marks.txt')..writeAsStringSync('');
    final prefs = await SharedPreferences.getInstance();
    final review = _mode == 'review';
    ExportSheet.testOutDir = (await outDir()).path; // no system share sheet (it lists the owner's contacts)

    // A free user with only the samples (an earlier run may have bought Pro).
    await prefs.remove('is_pro');
    await bootstrap();
    await Library.instance.wipe();
    await Packs.instance.delete('ja'); // the review video downloads it
    PurchaseService.instance.debugSetPro(!review);
    final vi = t.vi;
    await $.pumpWidget(const VoxlaceApp());
    await _wait($, 1);

    if (review) {
      // A meeting recording already imported (the Files picker would show the owner's own files).
      final meeting = await _import(vi ? 'vi5.m4a' : 'en5.m4a', vi ? 'Họp nhóm thứ Hai' : 'Monday team meeting');
      await _wait($, 1);
      await $.platform.mobile.pressHome();
      await Future.delayed(const Duration(seconds: 1));
      _mark('start');
      await Future.delayed(const Duration(seconds: 2));
      await $.platform.mobile.openApp();
      await _wait($, 3);

      // Transcribe it on the phone.
      await $(Key('rec_${meeting.id}')).tap();
      await _wait($, 2);
      await $(vi ? #tx_lang_vi : #tx_lang_en).tap();
      await _wait($, 1);
      await $(#tx_start).tap();
      await until($, () => meeting.txState == TxState.done, const Duration(minutes: 3), 'transcribed');
      await _wait($, 2);
      final s = $.tester.state<RecordingScreenState>(find.byType(RecordingScreen));

      // Tap a line: playback starts there.
      await $(#seg_2).tap();
      await _wait($, 4);
      await PlayerService.instance.pause();
      await _wait($, 1);

      // Fix a word in a line.
      await $(#seg_more_1).tap();
      await _wait($, 1);
      await $(#seg_menu_edit).tap();
      await _wait($, 1);
      final field = find.byKey(const Key('edit_field'));
      final ctl = $.tester.widget<TextField>(field).controller!;
      ctl.text = '${ctl.text.replaceAll(RegExp(r'[.]$'), '')} (checked)';
      await _wait($, 2);
      await $(#edit_save).tap();
      await _wait($, 2);

      // Export lines 2-4 as an audio clip with its text.
      s.startSelect(2);
      await _wait($, 1);
      s.tapSelect(4);
      await _wait($, 2);
      await $(#range_export).tap();
      await _wait($, 3);
      await $(#range_cancel).tap();
      await _wait($, 1);
      Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();
      await _wait($, 2);

      // Search every recording, typed without diacritics; tap play on a result.
      await _type($, 'home_search', vi ? 'cong vien' : 'football');
      await _wait($, 2);
      final play = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && '${(w.key as ValueKey).value}'.startsWith('hit_play_'),
      );
      await $.tester.tap(play.first);
      await _wait($, 5);
      await PlayerService.instance.pause();
      Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();
      await _wait($, 1);
      await _type($, 'home_search', '');
      FocusManager.instance.primaryFocus?.unfocus();
      await _wait($, 1);

      // Record a few seconds with a marker.
      await _record($);

      // A second own recording: transcribing it needs Pro. Buy it.
      final second = await _import(vi ? 'en5.m4a' : 'vi5.m4a', vi ? 'Phỏng vấn (tiếng Anh)' : 'Interview (Vietnamese)');
      await _wait($, 2);
      await $(Key('rec_${second.id}')).tap();
      await _wait($, 2);
      await $(vi ? #tx_lang_en : #tx_lang_vi).tap();
      await _wait($, 1);
      await $(#tx_start).tap();
      await until($, () => find.byType(PaywallScreen).evaluate().isNotEmpty, const Duration(seconds: 10), 'paywall');
      await _wait($, 3);
      await $(#paywall_buy).tap();
      final end = DateTime.now().add(const Duration(seconds: 60));
      while (!PurchaseService.instance.isPro && DateTime.now().isBefore(end)) {
        await $.pump(const Duration(milliseconds: 200));
      }
      await _wait($, 2);
      // Unlocked: the transcription runs.
      await until(
        $,
        () => (Transcriber.instance.live[second.id] ?? const []).length >= 3 || second.txState == TxState.done,
        const Duration(minutes: 2),
        'transcribing after purchase',
      );
      await _wait($, 4);
      Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();
      await _wait($, 1);

      // Another language: download its pack (needs internet once), then transcribe on the phone.
      final ja = await _import('ja1.m4a', vi ? 'Bài giảng tiếng Nhật' : 'Japanese lecture');
      await _wait($, 1);
      await $(Key('rec_${ja.id}')).tap();
      await _wait($, 2);
      await _pickJapanese($);
      await $(#tx_download).tap();
      await until($, () => !Packs.instance.downloading('ja'), const Duration(minutes: 3), 'download');
      await _wait($, 2);
      await $(#tx_start).tap();
      await until($, () => ja.txState == TxState.done, const Duration(minutes: 2), 'japanese transcribed');
      await _wait($, 4);
    } else {
      // Preview: a long recording already transcribed (Pro), search and play from the hit.
      final id = await seedTranscribed(
        vi ? 'Tọa đàm du lịch và thiên nhiên' : 'Seminar: travel & science',
        vi ? 'vi45.m4a' : 'en45.m4a',
        vi ? 'vi45.jsonl' : 'en45.jsonl',
        vi ? TxLang.vi : TxLang.en,
      );
      // Imported before the start mark so it is already in the library.
      final other = await _import(vi ? 'en5.m4a' : 'vi5.m4a', vi ? 'Bài giảng' : 'Lecture');
      await _wait($, 1);
      _mark('start');
      await _wait($, 1.5);
      await _type($, 'home_search', vi ? 'cong vien quoc gia' : 'national park');
      FocusManager.instance.primaryFocus?.unfocus();
      await _wait($, 1.5);
      await $.tester.tap(find.byKey(Key('hit_play_${id}_${_firstHit(id)}')).first);
      await _wait($, 3.5);
      await PlayerService.instance.pause();
      final s = $.tester.state<RecordingScreenState>(find.byType(RecordingScreen));
      final i = s.activeIndex() < 0 ? 0 : s.activeIndex();
      s.startSelect(i);
      await _wait($, 0.7);
      s.tapSelect(i + 2);
      await _wait($, 2.5);
      await $(#range_cancel).tap();
      Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();
      await _wait($, 0.7);
      await typeInto($, 'home_search', '');
      FocusManager.instance.primaryFocus?.unfocus();
      await _wait($, 0.8);
      // 70+ languages: the picker on a recording that isn't transcribed yet.
      await $(Key('rec_${other.id}')).tap();
      await _wait($, 1);
      await _pickJapanese($, browse: true, pause: 1.5);
    }
    _mark('end');
    final out = await Results.open('results.txt');
    out.log('demo $_mode: pro=${PurchaseService.instance.isPro}, clips=${ExportSheet.lastFiles.length}');
    if (review) expect(PurchaseService.instance.isPro, isTrue, reason: 'purchase did not complete');
  });
}

Future<Recording> _import(String fixtureName, String title) async {
  final tmp = '${Directory.systemTemp.path}/demo_${DateTime.now().microsecondsSinceEpoch}.m4a';
  File(await fixture(fixtureName)).copySync(tmp);
  return Library.instance.importFile(tmp, title, 'm4a');
}

int _firstHit(String id) {
  final segs = Library.instance.segments(id);
  final q = t.vi ? 'công viên quốc gia' : 'national park';
  final i = segs.indexWhere((s) => s.text.toLowerCase().contains(q));
  return i < 0 ? 0 : i;
}

/// Opens the language list, (scrolls it,) searches for Japanese and picks it.
Future<void> _pickJapanese(PatrolIntegrationTester $, {bool browse = false, num pause = 2}) async {
  await $(#tx_lang_more).tap();
  await _wait($, pause);
  if (browse) {
    await $.tester.drag(find.byKey(const Key('lang_list')), const Offset(0, -500));
    await _wait($, pause);
  }
  await typeInto($, 'lang_search', t.vi ? 'nhat' : 'japan');
  await _wait($, pause);
  await $(#lang_ja).tap();
  await _wait($, 2);
}

Future<void> _record(PatrolIntegrationTester $) async {
  await $(#home_record).tap();
  await _wait($, 1);
  if (await $.platform.mobile.isPermissionDialogVisible(timeout: const Duration(seconds: 2))) {
    await $.platform.mobile.grantPermissionWhenInUse();
  }
  await until($, () => find.byType(RecordScreen).evaluate().isNotEmpty, const Duration(seconds: 5), 'recorder');
  await _wait($, 3);
  await $(#record_marker).tap();
  await _wait($, 2);
  await $(#record_stop).tap();
  await until($, () => find.byType(RecordingScreen).evaluate().isNotEmpty, const Duration(seconds: 20), 'saved');
  await _wait($, 2);
  Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();
  await _wait($, 1);
}

Future<void> _type(PatrolIntegrationTester $, String key, String text) async {
  await $(Key(key)).tap();
  await typeInto($, key, text);
}

void _mark(String name) =>
    _marks.writeAsStringSync('$name ${DateTime.now().toUtc().toIso8601String()}\n', mode: FileMode.append);

Future<void> _wait(PatrolIntegrationTester $, num seconds) => settle($, seconds: seconds.toDouble());
