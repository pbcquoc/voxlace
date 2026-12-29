// Logs tinylid's probabilities on the phone for a few fixtures (debugging pre-selection).
import 'package:patrol/patrol.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/services/asr.dart';
import 'package:voxlace/services/lang_pick.dart';
import 'package:voxlace/services/packs.dart';

import 'common.dart';

void main() {
  patrolTest('lid probe', ($) async {
    final out = await Results.open('results.txt');
    await bootstrap();
    final p = Packs.instance;
    for (final f in ['owner_short.m4a', 'vi5.m4a', 'ko1.m4a']) {
      final d = await Asr.instance.detect(audio: await fixture(f), lid: p.lid, vad: p.vad);
      final top = (d.probs.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(6);
      final pick = LangPick.choose(d.probs, {'vi', 'en', 'ru', 'uk'});
      out.log(
        '$f speech ${d.speech.toStringAsFixed(1)} s: ${top.map((e) => '${e.key}=${e.value.toStringAsFixed(3)}').join(' ')} -> ${pick?.code} ${pick?.confident}',
      );
    }
  });
}
