// Detect with languages beyond Vietnamese/English:
//  1. Korean recording, Korean pack not on the phone -> Detect suggests it -> download -> transcription starts by
//     itself, Korean script.
//  2. Vietnamese recording -> no suggestion, Vietnamese.
//  3. Vietnamese then Korean in one recording (pack now downloaded) -> Detect picks both per 30 s part.
// Fixtures: Library/bench/{ko1,mixko,vi5}.m4a (FLEURS, tool/push_fixtures.sh). Needs internet (download).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/models/recording.dart';
import 'package:voxlace/screens/home_screen.dart';
import 'package:voxlace/screens/recording_screen.dart';
import 'package:voxlace/services/library.dart';
import 'package:voxlace/services/packs.dart';
import 'package:voxlace/services/purchase_service.dart';

import 'common.dart';

bool _hangul(String s) => s.runes.any((c) => c >= 0xAC00 && c <= 0xD7A3);
bool _viMarks(String s) =>
    RegExp(r'[ăâđêôơưạảấầẩẫậắằẳẵặẹẻẽếềểễệịỉĩọỏốồổỗộớờởỡợụủũứừửữựỳỷỹỵ]').hasMatch(s.toLowerCase());

void main() {
  patrolTest('detect suggests and uses other languages', timeout: const Timeout(Duration(minutes: 15)), ($) async {
    final out = await Results.open('results.txt');
    final shots = await shotsDir();
    await bootstrap();
    PurchaseService.instance.debugSetPro(true);
    await Library.instance.wipe();
    await Packs.instance.delete('ko');
    await $.pumpWidget(const VoxlaceApp());
    await settle($);
    final home = $.tester.state<HomeScreenState>(find.byType(HomeScreen, skipOffstage: false));

    RecordingScreenState screen() => $.tester.state<RecordingScreenState>(find.byType(RecordingScreen));

    Future<Recording> open(String fixtureName, String title, {required String heard}) async {
      final tmp = '${Directory.systemTemp.path}/$fixtureName';
      File(await fixture(fixtureName)).copySync(tmp);
      final r = await Library.instance.importFile(tmp, title, 'm4a');
      final sw = Stopwatch()..start();
      home.openRecording(r);
      // Opening it listens to the start and pre-selects the language heard.
      await until(
        $,
        () => find.byType(RecordingScreen).evaluate().isNotEmpty && screen().lang.name == heard,
        const Duration(seconds: 15),
        'pre-selected $heard',
      );
      out.log('$fixtureName: pre-selected ${screen().lang.name} ${sw.elapsedMilliseconds} ms after opening');
      await settle($, seconds: 0.8);
      expect(find.byKey(const Key('tx_detected')), findsOneWidget);
      return r;
    }

    Future<void> done(Recording r) async {
      await until($, () => r.txState == TxState.done || r.txState == TxState.failed, const Duration(minutes: 5), 'tx');
      expect(r.txState, TxState.done, reason: r.txError);
      await settle($, seconds: 1);
    }

    void back() => Navigator.of($.tester.element(find.byType(RecordingScreen))).pop();

    // 0. A short, quiet phone recording (the owner's own 10 s test: 3 s of speech, not sure enough to suggest a
    // download) still gets Vietnamese pre-selected. Fixture kept out of git.
    final shortRec = await open('owner_short.m4a', 'Ghi âm ngắn', heard: 'vi');
    await snap($, shots, 'det_0_short_preselected');
    expect(shortRec.txState, TxState.none);
    back();
    await settle($, seconds: 1);

    // 1. Korean, not downloaded.
    final ko = await open('ko1.m4a', '한국어 강의', heard: 'ko');
    expect(find.byKey(const Key('tx_download')), findsOneWidget, reason: 'Korean pre-selected: its download shows');
    await snap($, shots, 'det_0_preselected');
    // Detect chosen by hand still offers the pack when starting.
    await tapFast($, 'tx_lang_auto', seconds: 0.6);
    await snap($, shots, 'det_1_auto');
    var sw = Stopwatch()..start();
    await $(#tx_start).tap();
    await until(
      $,
      () => find.byKey(const Key('lang_suggest')).evaluate().isNotEmpty,
      const Duration(seconds: 20),
      'suggestion',
    );
    out.log('ko: suggestion after ${sw.elapsedMilliseconds} ms');
    expect(find.textContaining(RegExp('Korean|Hàn')), findsWidgets);
    await settle($, seconds: 0.6);
    await snap($, shots, 'det_2_suggest');
    sw = Stopwatch()..start();
    await tapFast($, 'lang_suggest_download', seconds: 1);
    await snap($, shots, 'det_3_downloading');
    await done(ko);
    final koText = Library.instance.segments(ko.id).map((s) => s.text).join(' ');
    out.log(
      'ko: download + transcribe ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s, lang ${ko.txLang.name}',
    );
    out.log('ko text: ${koText.length > 200 ? koText.substring(0, 200) : koText}');
    expect(ko.txLang.name, 'ko');
    expect(_hangul(koText), isTrue, reason: 'Korean script');
    await snap($, shots, 'det_4_korean');
    back();
    await settle($, seconds: 1);

    // 2. Vietnamese: no suggestion.
    final vi = await open('vi5.m4a', 'Bài giảng tiếng Việt', heard: 'vi');
    await snap($, shots, 'det_0_vi_preselected');
    await tapFast($, 'tx_lang_auto', seconds: 0.6);
    await $(#tx_start).tap();
    await settle($, seconds: 2);
    expect(find.byKey(const Key('lang_suggest')), findsNothing, reason: 'no suggestion for Vietnamese');
    await done(vi);
    final viText = Library.instance.segments(vi.id).map((s) => s.text).join(' ');
    out.log('vi: no suggestion, ${Library.instance.segments(vi.id).length} lines, marks ${_viMarks(viText)}');
    expect(_viMarks(viText), isTrue);
    expect(_hangul(viText), isFalse);
    back();
    await settle($, seconds: 1);

    // 3. Vietnamese then Korean, Korean downloaded: both, per part.
    final mix = await open('mixko.m4a', 'Việt + Hàn', heard: 'vi');
    await tapFast($, 'tx_lang_auto', seconds: 0.6);
    await $(#tx_start).tap();
    await settle($, seconds: 2);
    expect(find.byKey(const Key('lang_suggest')), findsNothing, reason: 'starts in Vietnamese: no suggestion');
    await done(mix);
    final segs = Library.instance.segments(mix.id);
    final early = segs.where((s) => s.t1 <= 40000).map((s) => s.text).join(' ');
    final late = segs.where((s) => s.t0 >= 50000).map((s) => s.text).join(' ');
    out.log(
      'mix: ${segs.length} lines; 0-40 s vi marks ${_viMarks(early)} hangul ${_hangul(early)}; '
      '50 s+ hangul ${_hangul(late)}',
    );
    expect(_viMarks(early), isTrue, reason: 'Vietnamese part');
    expect(_hangul(late), isTrue, reason: 'Korean part');
    await snap($, shots, 'det_5_mixed');
    await $.tester.drag(find.byType(ScrollablePositionedList), const Offset(0, -450));
    await settle($, seconds: 1);
    await snap($, shots, 'det_6_mixed_korean');

    await Packs.instance.delete('ko');
  });
}
