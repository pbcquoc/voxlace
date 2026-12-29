import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:patrol/patrol.dart';
import 'package:voxlace/models/recording.dart';
import 'package:voxlace/screens/recording_screen.dart';
import 'package:voxlace/services/library.dart';

const _test = MethodChannel('voxlace/test');

/// Lines written to `Library/test/<name>` (print output doesn't reach the Mac in release device runs).
class Results {
  Results._(this._file);
  final File _file;
  static Future<Results> open(String name, {bool append = false}) async {
    final d = await testDir();
    final f = File('${d.path}/$name');
    if (!append) f.writeAsStringSync('');
    return Results._(f);
  }

  void log(String line) {
    _file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    // ignore: avoid_print
    print('[T] $line');
  }
}

/// Library/test: kept out of Documents (and out of backups).
Future<Directory> testDir() async {
  final lib = await getLibraryDirectory();
  return Directory('${lib.path}/test')..createSync(recursive: true);
}

Future<Directory> shotsDir({bool clear = true}) async {
  final d = Directory('${(await testDir()).path}/shots');
  if (clear && d.existsSync()) d.deleteSync(recursive: true);
  return d..createSync(recursive: true);
}

/// Exported files land here (tool/device_test.sh pulls them to build/test_out).
Future<Directory> outDir({bool clear = true}) async {
  final d = Directory('${(await testDir()).path}/out');
  if (clear && d.existsSync()) d.deleteSync(recursive: true);
  return d..createSync(recursive: true);
}

/// Audio fixtures pushed by the scripts (Library/bench, Library/test/fixtures).
Future<String> fixture(String name) async {
  final lib = await getLibraryDirectory();
  for (final p in ['${lib.path}/test/fixtures/$name', '${lib.path}/bench/$name']) {
    if (File(p).existsSync()) return p;
  }
  throw StateError('fixture $name missing');
}

/// Lets animations finish without pumpAndSettle (progress indicators never settle).
Future<void> settle(PatrolIntegrationTester $, {double seconds = 1}) async {
  for (var i = 0; i < seconds * 20; i++) {
    await $.pump(const Duration(milliseconds: 50));
  }
}

Future<void> until(PatrolIntegrationTester $, bool Function() ok, Duration timeout, String what) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw StateError('timed out waiting for $what');
    await $.pump(const Duration(milliseconds: 100));
  }
}

Future<void> snap(PatrolIntegrationTester $, Directory shots, String name) async {
  await $.pump();
  await _test.invokeMethod('snapshot', {'path': '${shots.path}/$name.png'});
}

/// Tap without pumpAndSettle, then let it draw.
Future<void> tapFast(PatrolIntegrationTester $, String key, {double seconds = 0.5}) async {
  await $.tester.tap(find.byKey(Key(key)));
  await settle($, seconds: seconds);
}

/// Types into a field's controller (keyboard input doesn't reach fields reliably in device runs).
Future<void> typeInto(PatrolIntegrationTester $, String key, String text) async {
  final f = find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField), matchRoot: true);
  final w = $.tester.widget<TextField>(f.first);
  w.controller!.text = text;
  w.onChanged?.call(text);
  await $.pump();
}

RecordingScreenState recScreen(PatrolIntegrationTester $) =>
    $.tester.state<RecordingScreenState>(find.byType(RecordingScreen));

void unfocus() => FocusManager.instance.primaryFocus?.unfocus();

/// Adds a recording with a ready transcript taken from an on-device engine run (partial.jsonl format), so UI
/// tests don't wait for a 45-minute transcription. Returns its id.
Future<String> seedTranscribed(String title, String audioFixture, String jsonlFixture, TxLang lang) async {
  final lib = Library.instance;
  final src = await fixture(audioFixture);
  final tmp = '${(await getTemporaryDirectory()).path}/seed_${DateTime.now().microsecondsSinceEpoch}.m4a';
  await File(src).copy(tmp);
  final r = await lib.importFile(tmp, title, audioFixture.split('.').last);
  final segs = <Segment>[];
  for (final line in File(await fixture(jsonlFixture)).readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    final c = jsonDecode(line) as Map<String, dynamic>;
    for (final s in c['segs'] as List) {
      final l = s as List;
      segs.add(
        Segment(
          t0: (l[0] as num).toInt(),
          t1: (l[1] as num).toInt(),
          text: l[2] as String,
          p: (l[3] as num).toDouble(),
          lang: c['lang'] as String,
        ),
      );
    }
  }
  await lib.saveSegments(r, segs);
  r
    ..txState = TxState.done
    ..txLang = lang
    ..txProgress = 1;
  await lib.save(r);
  return r.id;
}
