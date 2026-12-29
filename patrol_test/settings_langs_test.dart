// Settings -> Downloaded languages -> Download more languages: download Korean from the list (stays open, shows %),
// then it is listed as downloaded and can be deleted. Needs internet.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:patrol/patrol.dart';
import 'package:voxlace/l10n.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/services/packs.dart';

import 'common.dart';

void main() {
  patrolTest('download a language from Settings', timeout: const Timeout(Duration(minutes: 8)), ($) async {
    final out = await Results.open('results.txt');
    final shots = await shotsDir();
    await bootstrap();
    await Packs.instance.delete('ko');
    await $.pumpWidget(const VoxlaceApp());
    await settle($);

    await tapFast($, 'home_settings', seconds: 1);
    await tapFast($, 'settings_langs', seconds: 1.2);
    await snap($, shots, 'set_1_downloaded');
    await tapFast($, 'langpack_add', seconds: 1.2);
    await snap($, shots, 'set_2_list');
    await typeInto($, 'lang_search', t.vi ? 'han' : 'korean');
    await settle($, seconds: 0.6);
    final sw = Stopwatch()..start();
    await tapFast($, 'lang_ko', seconds: 0.8);
    expect(Packs.instance.downloading('ko'), isTrue, reason: 'tap starts the download');
    expect(find.byKey(const Key('lang_list')), findsOneWidget, reason: 'sheet stays open');
    await snap($, shots, 'set_3_downloading');
    await until($, () => !Packs.instance.downloading('ko'), const Duration(minutes: 4), 'download');
    expect(Packs.instance.path('ko'), isNotNull);
    out.log('settings: ko downloaded in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s');
    await settle($, seconds: 0.6);
    await snap($, shots, 'set_4_done');

    Navigator.of($.tester.element(find.byKey(const Key('lang_list')))).pop();
    await settle($, seconds: 1);
    expect(find.byKey(const Key('langpack_ko')), findsOneWidget);
    await snap($, shots, 'set_5_listed');
    await tapFast($, 'langpack_delete_ko', seconds: 0.8);
    await tapFast($, 'langpack_delete_ok', seconds: 1);
    expect(Packs.instance.path('ko'), isNull);
    out.log('settings: ko deleted');
  });
}
