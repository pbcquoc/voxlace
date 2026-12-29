import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'languages.dart';

/// The speech models on the phone: the packs bundled with the app (Vietnamese, English/Russian/Ukrainian), and the
/// ones the user downloads for other languages from our mirror's GitHub release. A download is checked against its
/// SHA-256 before it is unpacked, and is kept out of backups (it can always be downloaded again).
class Packs extends ChangeNotifier {
  Packs._();
  static final instance = Packs._();

  static const release = 'https://github.com/pbcquoc/tinyasr-models/releases/download/v1-8bdecc4';
  static const _ch = MethodChannel('voxlace/asr');

  late String dir;
  final Map<String, String> _bundled = {};
  String lid = '';
  String vad = '';

  /// Download progress (0..1) of the packs being fetched.
  final Map<String, double> progress = {};
  final Map<String, HttpClient> _clients = {};

  /// Packs whose last download failed (shown with a retry).
  final Set<String> failed = {};

  Future<void> init() async {
    dir = '${(await getApplicationSupportDirectory()).path}/tinyasr';
    Directory(dir).createSync(recursive: true);
    try {
      final m = Map<String, dynamic>.from(await _ch.invokeMethod('models') as Map);
      if (m['vi'] != null) _bundled['vi'] = m['vi'] as String;
      if (m['en'] != null) _bundled['en-ru-uk'] = m['en'] as String;
      lid = m['lid'] as String? ?? '';
      vad = m['vad'] as String? ?? '';
    } catch (_) {
      // Unit tests: no native side.
    }
  }

  bool isBundled(String pack) => _bundled.containsKey(pack);

  /// The pack file, if it is on the phone.
  String? path(String pack) {
    if (_bundled[pack] case final p?) return p;
    final f = File('$dir/$pack.tzf');
    return f.existsSync() ? f.path : null;
  }

  bool installed(String langCode) {
    final l = langByCode(langCode);
    return l != null && path(l.pack) != null;
  }

  bool downloading(String pack) => progress.containsKey(pack);

  /// Downloaded (not bundled) packs with their size on disk.
  List<({String pack, int bytes})> downloaded() {
    final out = <({String pack, int bytes})>[];
    for (final p in packs.keys) {
      if (isBundled(p)) continue;
      final f = File('$dir/$p.tzf');
      if (f.existsSync()) out.add((pack: p, bytes: f.lengthSync()));
    }
    return out;
  }

  /// Downloads, checks and unpacks a pack. True when it is ready.
  Future<bool> download(String pack) async {
    final info = packs[pack];
    if (info == null) return false;
    if (path(pack) != null) return true;
    if (downloading(pack)) return false;
    failed.remove(pack);
    progress[pack] = 0;
    notifyListeners();
    final gz = File('$dir/$pack.tzf.gz.part');
    final tmp = File('$dir/$pack.tzf.part');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    _clients[pack] = client;
    try {
      final req = await client.getUrl(Uri.parse('$release/$pack.tzf.gz'));
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final total = res.contentLength > 0 ? res.contentLength : info.gzBytes;
      final sink = gz.openWrite();
      var got = 0;
      var lastNotify = DateTime(2000);
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (DateTime.now().difference(lastNotify).inMilliseconds > 150) {
          lastNotify = DateTime.now();
          progress[pack] = (got / total).clamp(0, 0.99);
          notifyListeners();
        }
      }
      await sink.close();
      final digest = await sha256.bind(gz.openRead()).first;
      if (digest.toString() != info.sha256) throw const FormatException('checksum');
      await gz.openRead().transform(gzip.decoder).pipe(tmp.openWrite());
      tmp.renameSync('$dir/$pack.tzf');
      try {
        await _ch.invokeMethod('noBackup', {'path': '$dir/$pack.tzf'});
      } catch (_) {}
      return true;
    } catch (e) {
      debugPrint('pack $pack: $e');
      if (_clients.containsKey(pack)) failed.add(pack); // not when cancelled
      return false;
    } finally {
      _clients.remove(pack)?.close(force: true);
      for (final f in [gz, tmp]) {
        if (f.existsSync()) f.deleteSync();
      }
      progress.remove(pack);
      notifyListeners();
    }
  }

  void cancel(String pack) {
    _clients.remove(pack)?.close(force: true);
  }

  Future<void> delete(String pack) async {
    if (isBundled(pack)) return;
    final f = File('$dir/$pack.tzf');
    if (f.existsSync()) f.deleteSync();
    notifyListeners();
  }
}
