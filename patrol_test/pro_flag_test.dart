// The owner's device build (--dart-define=PRO_UNLOCKED=true) starts as Pro without a purchase.
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:voxlace/main.dart';
import 'package:voxlace/services/purchase_service.dart';

import 'common.dart';

void main() {
  patrolTest('PRO_UNLOCKED build is Pro', ($) async {
    final out = await Results.open('results.txt');
    final shots = await shotsDir();
    await bootstrap();
    await $.pumpWidget(const VoxlaceApp());
    await settle($);
    out.log('isPro ${PurchaseService.instance.isPro}');
    expect(PurchaseService.instance.isPro, isTrue);
    await tapFast($, 'home_settings', seconds: 1.2);
    await snap($, shots, 'pro_settings');
  });
}
