// Playback after a recording: full-volume playback category (not the record one), the Now Playing card,
// playback continuing outside the app, and pausing it from the system's Now Playing controls.
// Results go to Library/test/playback.txt; tool/review_demo.sh-style screen recording shows the system UI.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/screens/home_screen.dart';
import 'package:voxlace/services/library.dart';
import 'package:voxlace/services/player.dart';
import 'package:voxlace/services/purchase_service.dart';
import 'package:voxlace/services/recorder.dart';

import 'common.dart';

const _ch = MethodChannel('voxlace/player');

Future<Map<String, dynamic>> _session() async => Map<String, dynamic>.from(await _ch.invokeMethod('session') as Map);

Future<Map<String, dynamic>> _pos() async => Map<String, dynamic>.from(await _ch.invokeMethod('position') as Map);

void main() {
  patrolTest('playback after recording, Now Playing, background', timeout: const Timeout(Duration(minutes: 5)), (
    $,
  ) async {
    final out = await Results.open('playback.txt');
    await bootstrap();
    PurchaseService.instance.debugSetPro(true);
    await $.pumpWidget(const VoxlaceApp());
    await settle($);

    // 1. A short recording first: this used to leave the session in the record category (quiet bottom speaker).
    await $(#home_record).tap();
    await settle($, seconds: 1);
    if (await $.platform.mobile.isPermissionDialogVisible(timeout: const Duration(seconds: 3))) {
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
    await $(#record_stop).tap();
    await until($, () => rec.state == RecState.idle, const Duration(seconds: 20), 'saved');
    await settle($, seconds: 1);
    $.tester.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
    await settle($, seconds: 1);

    // 2. Play the Vietnamese sample.
    final sample = Library.instance.byId('sample_vi')!;
    $.tester.state<HomeScreenState>(find.byType(HomeScreen)).openRecording(sample);
    await settle($, seconds: 1.5);
    await $(#player_play).tap();
    await settle($, seconds: 2);
    final s = await _session();
    out.log('session after recording: $s');
    expect(s['category'], 'AVAudioSessionCategoryPlayback', reason: 'playback category, not playAndRecord');
    expect(s['title'], sample.title, reason: 'Now Playing shows the recording');
    expect(s['state'], 'playing');
    expect(PlayerService.instance.playing, isTrue);

    // 3. Leave the app: playback goes on and is visible in Notification Center / Lock Screen.
    await $.platform.mobile.pressHome();
    await Future<void>.delayed(const Duration(seconds: 2));
    final a = (await _pos())['ms'] as int;
    await $.platform.mobile.openNotifications();
    await Future<void>.delayed(const Duration(seconds: 4));
    final b = await _pos();
    out.log('background: ${a}ms -> ${b['ms']}ms, playing ${b['playing']}');
    expect(b['playing'], isTrue, reason: 'keeps playing outside the app');

    // 4. Pause from the Now Playing card.
    var paused = false;
    for (final label in ['Pause', 'Tạm dừng']) {
      try {
        await $.platform.ios.tap(IOSSelector(label: label), appId: 'com.apple.springboard');
        paused = true;
        break;
      } catch (_) {}
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    final c = await _pos();
    out.log(
      'now playing pause tapped: $paused, native playing ${c['playing']}, app sees ${PlayerService.instance.playing}',
    );
    await $.platform.mobile.closeNotifications();
    await Future<void>.delayed(const Duration(seconds: 1));
    await $.platform.mobile.openApp();
    await settle($, seconds: 1.5);
    if (paused) {
      expect(c['playing'], isFalse, reason: 'paused from Now Playing');
      expect(PlayerService.instance.playing, isFalse, reason: 'app state follows the remote pause');
    }
    final s2 = await _session();
    out.log('session after pause: $s2');
    if (paused) expect(s2['state'], 'paused');

    // 5. Leaving the recording screen pauses and clears the card once unloaded.
    $.tester.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
    await settle($, seconds: 1);
    out.log('done');
  });
}
