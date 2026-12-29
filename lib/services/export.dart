import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n.dart';
import '../models/recording.dart';
import 'library.dart';
import 'media.dart';
import 'text.dart';

enum ExportKind { txt, srt }

/// Builds export files in tmp/export (shared through the share sheet, then cleaned on the next export).
class Exporter {
  static Future<Directory> _dir() async {
    final tmp = await getTemporaryDirectory();
    final d = Directory('${tmp.path}/export');
    if (d.existsSync()) d.deleteSync(recursive: true);
    return d..createSync(recursive: true);
  }

  static String Function(String?) speakerFn(Recording r) =>
      (k) => k == null ? '' : speakerName(r, k, t.speakerN);

  /// The whole transcript as TXT or SRT.
  static Future<File> transcript(Recording r, ExportKind kind) async {
    final d = await _dir();
    final segs = Library.instance.segments(r.id);
    final name = safeName(r.title);
    final f = File('${d.path}/$name.${kind.name}');
    final body = kind == ExportKind.srt ? toSrt(segs, speakerFn(r)) : toTxt(r.title, segs, speakerFn(r));
    await f.writeAsString(body, flush: true);
    return f;
  }

  /// An audio clip of [from, to) plus its text: .m4a, .txt and a .srt timed from the clip's start (so it lines up
  /// when the clip is opened in another player).
  static Future<List<File>> clip(Recording r, int from, int to) async {
    final d = await _dir();
    final base = '${safeName(r.title)} ${clock(from).replaceAll(':', '.')}-${clock(to).replaceAll(':', '.')}';
    final audio = File('${d.path}/$base.m4a');
    await Media.clip(Library.instance.audioPath(r), audio.path, from, to);
    final segs = sliceSegments(Library.instance.segments(r.id), from, to, rebase: true);
    final srt = File('${d.path}/$base.srt')..writeAsStringSync(toSrt(segs, speakerFn(r)), flush: true);
    final txt = File('${d.path}/$base.txt')
      ..writeAsStringSync(toTxt('${r.title} (${clock(from)}–${clock(to)})', segs, speakerFn(r)), flush: true);
    return [audio, txt, srt];
  }

  // Backup ------------------------------------------------------------------

  /// Every recording folder (audio, edited transcript, markers, speakers) in one .zip for the Files app.
  static Future<File> backup() async {
    final d = await _dir();
    final now = DateTime.now();
    final stamp = '${now.year}-${_pad2(now.month)}-${_pad2(now.day)}';
    final f = File('${d.path}/Voxlace backup $stamp.zip');
    final enc = ZipFileEncoder()..create(f.path, level: 0);
    final lib = Library.instance;
    for (final r in lib.items) {
      final dir = lib.dir(r.id);
      for (final e in dir.listSync().whereType<File>()) {
        final n = e.uri.pathSegments.last;
        if (n.endsWith('.tmp') || n == 'partial.jsonl') continue;
        await enc.addFile(e, 'recordings/${r.id}/$n', 0);
      }
    }
    await enc.close();
    return f;
  }

  /// Restores a backup made by [backup]. Recordings with the same id are replaced by the backup's copy.
  /// Returns the number of recordings restored.
  static Future<int> restore(String zipPath) async {
    final tmp = await getTemporaryDirectory();
    final out = Directory('${tmp.path}/restore');
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    await extractFileToDisk(zipPath, out.path);
    final src = Directory('${out.path}/recordings');
    if (!src.existsSync()) throw const FormatException('not a Voxlace backup');
    final lib = Library.instance;
    var n = 0;
    for (final d in src.listSync().whereType<Directory>()) {
      if (!File('${d.path}/meta.json').existsSync()) continue;
      final id = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
      final dst = lib.dir(id);
      if (dst.existsSync()) dst.deleteSync(recursive: true);
      dst.createSync(recursive: true);
      for (final f in d.listSync().whereType<File>()) {
        await f
            .rename('${dst.path}/${f.uri.pathSegments.last}')
            .catchError((_) => f.copy('${dst.path}/${f.uri.pathSegments.last}'));
      }
      n++;
    }
    out.deleteSync(recursive: true);
    await lib.init();
    return n;
  }

  static String _pad2(int v) => v.toString().padLeft(2, '0');
}
