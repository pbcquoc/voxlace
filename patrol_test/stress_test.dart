// Risky parts on the device: transcription survives iOS killing the app (acceptance test 3), going to the
// background pauses and resumes it, and recording keeps going in the background. Timings go to
// Library/test/stress.txt.
//
// Patrol runs the tests in name order (hence the numbers) and starts the app fresh for each, so test 1 ends by exiting the process (like iOS killing it) and
// test 2 opens the app again and checks what was left on disk.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/models/recording.dart';
import 'package:voxlace/screens/home_screen.dart';
import 'package:voxlace/services/library.dart';
import 'package:voxlace/services/media.dart';
import 'package:voxlace/services/purchase_service.dart';
import 'package:voxlace/services/recorder.dart';
import 'package:voxlace/services/transcriber.dart';

import 'common.dart';

// 15 min Vietnamese (FLEURS): the engine does 30 s in ~1 s on an iPhone 12, so a shorter file ends before the kill.
const _audio = 'vi45s.m4a';

Future<Recording> _open(PatrolIntegrationTester $, String id) async {
  final r = Library.instance.byId(id)!;
  $.tester.state<HomeScreenState>(find.byType(HomeScreen)).openRecording(r);
  await settle($, seconds: 1.2);
  return r;
}

void main() {
  patrolTest('1 kill during transcription: start', timeout: const Timeout(Duration(minutes: 20)), ($) async {
    final out = await Results.open('stress.txt');
    await bootstrap();
    PurchaseService.instance.debugSetPro(true); // several own recordings; the free tier allows one
    await Library.instance.wipe();
    await $.pumpWidget(const VoxlaceApp());
    await settle($);
    // Short chunks so two are saved quickly.
    Transcriber.instance.chunkSec = 30;
    final src = await fixture(_audio);
    final tmp = '${Directory.systemTemp.path}/kill.m4a';
    File(src).copySync(tmp);
    final r = await Library.instance.importFile(tmp, 'Kill test', 'm4a');
    final orig = File(Library.instance.audioPath(r)).lengthSync();
    await _open($, r.id);
    await $(#tx_lang_vi).tap();
    final sw = Stopwatch()..start();
    await $(#tx_start).tap();
    await until($, () => Transcriber.instance.savedUntil(r) >= 55000, const Duration(minutes: 6), '2 chunks');
    out.log('kill: 2 chunks saved (${Transcriber.instance.savedUntil(r)} ms) after ${sw.elapsed.inSeconds} s');
    // Let the next chunk get going, then die mid-chunk.
    await settle($, seconds: 0.5);
    out.log('kill: progress ${(r.txProgress * 100).toStringAsFixed(0)}%, original $orig bytes; exiting now');
    File('${(await testDir()).path}/kill_id.txt').writeAsStringSync('${r.id} $orig');
    await Media.exitForTest();
  });

  patrolTest('2 kill during transcription: reopen and continue', timeout: const Timeout(Duration(minutes: 20)), (
    $,
  ) async {
    final out = await Results.open('stress.txt', append: true);
    final info = File('${(await testDir()).path}/kill_id.txt').readAsStringSync().split(' ');
    final sw = Stopwatch()..start();
    await bootstrap();
    PurchaseService.instance.debugSetPro(true); // several own recordings; the free tier allows one
    await $.pumpWidget(const VoxlaceApp());
    await settle($);
    out.log('reopen: app ready in ${sw.elapsedMilliseconds} ms');
    final r = Library.instance.byId(info[0])!;
    final saved = Transcriber.instance.savedUntil(r);
    final size = File(Library.instance.audioPath(r)).lengthSync();
    out.log(
      'reopen: state ${r.txState.name}, saved until $saved ms, original ${size == int.parse(info[1]) ? 'intact' : 'CHANGED'}',
    );
    expect(size, int.parse(info[1]), reason: 'original audio must be untouched');
    expect(r.txState, TxState.paused);
    expect(saved, greaterThanOrEqualTo(55000));
    await _open($, r.id);
    expect(find.byKey(const Key('tx_paused')), findsOneWidget);
    await snap($, await shotsDir(), 'stress_paused_after_kill');
    Transcriber.instance.chunkSec = 30;
    final t0 = Stopwatch()..start();
    await $(#tx_continue).tap();
    await until($, () => r.txState == TxState.done, const Duration(minutes: 10), 'done');
    out.log('reopen: finished the rest in ${t0.elapsed.inSeconds} s');
    final segs = Library.instance.segments(r.id);
    // No line lost or repeated across the kill: times only go forward and reach the end.
    var back = 0;
    for (var i = 1; i < segs.length; i++) {
      if (segs[i].t0 < segs[i - 1].t0) back++;
    }
    out.log('reopen: ${segs.length} lines, last ends ${segs.last.t1} of ${r.durationMs} ms, $back out of order');
    expect(back, 0);
    expect(segs.last.t1, greaterThan(r.durationMs - 20000));
    expect(File(Library.instance.partialPath(r)).existsSync(), isFalse);
  });

  patrolTest(
    '3 background pauses transcription, foreground resumes it',
    timeout: const Timeout(Duration(minutes: 20)),
    ($) async {
      final out = await Results.open('stress.txt', append: true);
      await bootstrap();
      PurchaseService.instance.debugSetPro(true); // several own recordings; the free tier allows one
      await $.pumpWidget(const VoxlaceApp());
      await settle($);
      Transcriber.instance.chunkSec = 30;
      final tmp = '${Directory.systemTemp.path}/bg.m4a';
      File(await fixture(_audio)).copySync(tmp);
      final r = await Library.instance.importFile(tmp, 'Background test', 'm4a');
      await _open($, r.id);
      await $(#tx_lang_vi).tap();
      await $(#tx_start).tap();
      await until($, () => Transcriber.instance.savedUntil(r) >= 25000, const Duration(minutes: 4), 'first chunk');
      for (var round = 1; round <= 3; round++) {
        await $.platform.mobile.pressHome();
        await Future<void>.delayed(const Duration(seconds: 4));
        final sw = Stopwatch()..start();
        await $.platform.mobile.openApp();
        await until($, () => Transcriber.instance.isActive(r), const Duration(seconds: 20), 'resume $round');
        out.log('background $round: resumed ${sw.elapsedMilliseconds} ms after reopening, state ${r.txState.name}');
        await settle($, seconds: 6);
      }
      await until($, () => r.txState == TxState.done, const Duration(minutes: 10), 'done');
      final segs = Library.instance.segments(r.id);
      var back = 0;
      for (var i = 1; i < segs.length; i++) {
        if (segs[i].t0 < segs[i - 1].t0) back++;
      }
      out.log('background: done, ${segs.length} lines, $back out of order');
      expect(back, 0);
    },
  );

  patrolTest('4 recording continues in the background', timeout: const Timeout(Duration(minutes: 5)), ($) async {
    final out = await Results.open('stress.txt', append: true);
    await bootstrap();
    PurchaseService.instance.debugSetPro(true); // several own recordings; the free tier allows one
    await $.pumpWidget(const VoxlaceApp());
    await settle($);
    await $(#home_record).tap();
    await settle($, seconds: 1);
    if (await $.platform.mobile.isPermissionDialogVisible(timeout: const Duration(seconds: 3))) {
      // iOS 27 nests two "Allow" buttons in the mic alert, so the generic grant finds two; tap the first by id.
      try {
        await $.platform.ios.tap(
          const IOSSelector(identifier: 'kTCCServiceMicrophone-allow-button', instance: 0),
          appId: 'com.apple.springboard',
        );
      } catch (_) {
        await $.platform.mobile.grantPermissionWhenInUse();
      }
    }
    final rec = RecorderService.instance;
    await until($, () => rec.state == RecState.recording, const Duration(seconds: 10), 'recording');
    await settle($, seconds: 3);
    await $(#record_marker).tap();
    final sw = Stopwatch()..start();
    await $.platform.mobile.pressHome();
    await Future<void>.delayed(const Duration(seconds: 15));
    await $.platform.mobile.openApp();
    await settle($, seconds: 1);
    final before = rec.ms;
    out.log('rec background: ${sw.elapsed.inSeconds} s away, recorder at ${before ~/ 1000} s, state ${rec.state.name}');
    expect(before, greaterThan(17000), reason: 'kept recording while in the background');
    await $(#record_pause).tap();
    await settle($, seconds: 1);
    final p = rec.ms;
    await settle($, seconds: 2);
    expect(rec.ms - p, lessThan(300), reason: 'paused');
    await $(#record_pause).tap();
    await settle($, seconds: 2);
    final sw2 = Stopwatch()..start();
    await $(#record_stop).tap();
    await until($, () => rec.state == RecState.idle, const Duration(seconds: 20), 'saved');
    out.log('rec: stop+convert ${sw2.elapsedMilliseconds} ms');
    final r = Library.instance.items.firstWhere((x) => x.source == Source.recorded);
    out.log('rec: saved ${r.durationMs} ms ${r.formatLabel}, ${r.markers.length} marker(s), ${r.bytes} bytes');
    expect(r.markers.length, 1);
    expect(r.durationMs, greaterThan(19000));
    expect(File(Library.instance.cafPath(r)).existsSync(), isFalse);
  });
}
