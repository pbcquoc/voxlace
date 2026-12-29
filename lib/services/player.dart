import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Audio playback for the open recording (native AVAudioPlayer, channel "voxlace/player").
class PlayerService extends ChangeNotifier {
  PlayerService._();
  static final instance = PlayerService._();

  static const _ch = MethodChannel('voxlace/player');
  static const rates = [0.75, 1.0, 1.25, 1.5, 2.0];

  String? path;
  int ms = 0;
  int duration = 0;
  bool playing = false;
  double rate = 1;
  Timer? _poll;
  StreamSubscription? _events;

  /// Playback stops by itself here (end of an exported range / search hit preview); null = play to the end.
  int? stopAt;

  /// [title] is shown in Now Playing (Lock Screen / Control Center).
  Future<void> load(String p, {String title = ''}) async {
    if (path == p) return;
    await stop();
    // Remote commands (Lock Screen, headphones) and interruptions change playback outside the app.
    _events ??= const EventChannel('voxlace/player/events').receiveBroadcastStream().listen((_) => _external());
    final m = Map<String, dynamic>.from(await _ch.invokeMethod('load', {'path': p, 'title': title}) as Map);
    path = p;
    duration = m['ms'] as int;
    ms = 0;
    await _ch.invokeMethod('rate', {'rate': rate});
    notifyListeners();
  }

  Future<void> play() async {
    await _ch.invokeMethod('play');
    playing = true;
    _poll ??= Timer.periodic(const Duration(milliseconds: 120), (_) => _tick());
    notifyListeners();
  }

  Future<void> pause() async {
    await _ch.invokeMethod('pause');
    playing = false;
    await _tick();
  }

  Future<void> toggle() => playing ? pause() : play();

  Future<void> seek(int to, {bool play = false}) async {
    ms = to.clamp(0, duration);
    await _ch.invokeMethod('seek', {'ms': ms});
    notifyListeners();
    if (play && !playing) await this.play();
  }

  Future<void> skip(int deltaMs) => seek(ms + deltaMs);

  Future<void> setRate(double r) async {
    rate = r;
    await _ch.invokeMethod('rate', {'rate': r});
    notifyListeners();
  }

  Future<void> _external() async {
    if (path == null) return;
    await _tick();
    if (playing) _poll ??= Timer.periodic(const Duration(milliseconds: 120), (_) => _tick());
    notifyListeners();
  }

  Future<void> _tick() async {
    final m = Map<String, dynamic>.from(await _ch.invokeMethod('position') as Map);
    ms = m['ms'] as int;
    final was = playing;
    playing = m['playing'] == true;
    if (stopAt != null && ms >= stopAt!) {
      stopAt = null;
      await _ch.invokeMethod('pause');
      playing = false;
    }
    if (!playing) {
      _poll?.cancel();
      _poll = null;
    }
    if (was || playing) notifyListeners();
  }

  Future<void> stop() async {
    _poll?.cancel();
    _poll = null;
    playing = false;
    stopAt = null;
    if (path != null) await _ch.invokeMethod('unload');
    path = null;
    notifyListeners();
  }
}
