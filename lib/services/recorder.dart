import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/recording.dart';
import 'library.dart';

enum RecState { idle, recording, paused, saving }

/// In-app recording (native side: RecorderPlugin in ios/Runner/Audio.swift). Keeps going with the screen locked
/// (background audio mode). A phone call pauses it; the user resumes by hand and the recording is flagged.
class RecorderService extends ChangeNotifier {
  RecorderService._() {
    _events.receiveBroadcastStream().listen(_onEvent);
  }
  static final instance = RecorderService._();

  static const _ch = MethodChannel('voxlace/rec');
  static const _events = EventChannel('voxlace/rec/events');

  RecState state = RecState.idle;
  Recording? current;
  int ms = 0;
  double db = -160;

  /// Set when iOS paused the recording (call, Siri, another app); cleared when the user resumes.
  bool interrupted = false;
  Timer? _poll;

  /// Rolling input levels (0..1) for the meter.
  final List<double> levels = [];

  Future<bool> permission() async => await _ch.invokeMethod<String>('permission') == 'granted';

  Future<Recording> start() async {
    final r = await Library.instance.newRecording();
    current = r;
    ms = 0;
    interrupted = false;
    levels.clear();
    await _ch.invokeMethod('start', {'path': Library.instance.cafPath(r)});
    state = RecState.recording;
    _poll = Timer.periodic(const Duration(milliseconds: 100), (_) => _status());
    notifyListeners();
    return r;
  }

  Future<void> _status() async {
    final m = Map<String, dynamic>.from(await _ch.invokeMethod('status') as Map);
    if (m['active'] != true) return;
    ms = m['ms'] as int;
    db = (m['db'] as num).toDouble();
    final recording = m['recording'] == true;
    if (state == RecState.recording) {
      levels.add(recording ? ((db + 55) / 55).clamp(0.03, 1.0) : 0.03);
      if (levels.length > 120) levels.removeAt(0);
      // The OS stopped the recorder without telling us (rare): show it as paused.
      if (!recording && !interrupted && ms > 0) {
        interrupted = true;
        state = RecState.paused;
        _flag();
      }
    }
    notifyListeners();
  }

  void _onEvent(Object? e) {
    final m = Map<String, dynamic>.from(e as Map);
    if (current == null) return;
    if (m['type'] == 'interrupted' && state == RecState.recording) {
      interrupted = true;
      state = RecState.paused;
      HapticFeedback.heavyImpact();
      _flag();
      notifyListeners();
    }
  }

  void _flag() {
    final r = current;
    if (r == null) return;
    r.interrupted = true;
    Library.instance.save(r);
  }

  Future<void> pause() async {
    await _ch.invokeMethod('pause');
    state = RecState.paused;
    notifyListeners();
  }

  Future<bool> resume() async {
    final ok = await _ch.invokeMethod<bool>('resume') ?? false;
    if (ok) {
      state = RecState.recording;
      interrupted = false;
    }
    notifyListeners();
    return ok;
  }

  /// Adds a marker at the current time (saved right away so it survives a crash).
  Future<Marker?> mark() async {
    final r = current;
    if (r == null) return null;
    final m = Marker(ms);
    r.markers.add(m);
    await Library.instance.save(r);
    notifyListeners();
    return m;
  }

  /// Stops and converts to .m4a. Returns the finished recording.
  Future<Recording?> stop() async {
    final r = current;
    if (r == null) return null;
    _poll?.cancel();
    state = RecState.saving;
    notifyListeners();
    await _ch.invokeMethod('stop');
    try {
      await Library.instance.finishRecording(r);
    } finally {
      state = RecState.idle;
      current = null;
      notifyListeners();
    }
    return r;
  }
}
