import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'l10n.dart';
import 'screens/home_screen.dart';
import 'services/library.dart';
import 'services/packs.dart';
import 'services/purchase_service.dart';
import 'services/transcriber.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await bootstrap();
  runApp(const VoxlaceApp());
}

/// Everything `main` does before `runApp` (shared with the on-device tests).
Future<void> bootstrap() async {
  await L.load();
  // Portrait only (Info.plist). Store queries can be slow; don't block the first frame on them.
  PurchaseService.instance.init();
  await Library.instance.init();
  await Packs.instance.init();
  Transcriber.instance.init();
  LicenseRegistry.addLicense(_nativeLicenses);
}

/// Native components bundled in the iOS app (not Dart packages, so Flutter doesn't list them by itself).
Stream<LicenseEntry> _nativeLicenses() async* {
  final gpl = await rootBundle.loadString('assets/licenses/tinyasr_GPL-3.0.txt');
  final exception = await rootBundle.loadString('assets/licenses/tinyasr_exception.md');
  yield LicenseEntryWithLineBreaks(
    ['tinyasr (speech recognition engine and models)'],
    'Copyright (c) the tinyasr authors (github.com/dkaraush/tinyasr). Models trained primarily on YODAS v3 '
    '(ESPnet, CC BY 3.0). Source code: github.com/dkaraush/tinyasr, commit 8bdecc4; models mirrored at '
    'github.com/pbcquoc/tinyasr-models.\n\n$exception\n\n$gpl',
  );
  const items = [
    ('Silero VAD', 'MIT License. Copyright (c) 2020-present Silero Team.'),
    ('Google FLEURS (sample recordings)', 'Creative Commons Attribution 4.0 (CC BY 4.0).'),
  ];
  for (final (name, text) in items) {
    yield LicenseEntryWithLineBreaks([name], text);
  }
}

class VoxlaceApp extends StatelessWidget {
  const VoxlaceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: t.appName,
      debugShowCheckedModeBanner: false,
      // System texts (licence page, text selection menu, date pickers) follow the app language.
      locale: t.materialLocale,
      supportedLocales: [for (final c in uiLanguages) L(c).materialLocale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Right-to-left for Arabic, Persian, Hebrew, Urdu and Sorani (Material has no Sorani, so force it here).
      builder: (context, child) => Directionality(textDirection: t.direction, child: child!),
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: const HomeScreen(),
    );
  }
}
