import 'dart:async';

import 'package:flutter/services.dart';

typedef Probe = ({int ms, String codec, double sampleRate, int channels, int bytes});
typedef PickedFile = ({String path, String name, String ext});

/// Native helpers in ios/Runner/Audio.swift (channel "voxlace/media").
class Media {
  static const _ch = MethodChannel('voxlace/media');
  static const _rec = MethodChannel('voxlace/rec');
  static const _incoming = EventChannel('voxlace/media/incoming');

  static Future<Probe> probe(String path) async {
    final m = Map<String, dynamic>.from(await _ch.invokeMethod('probe', {'path': path}) as Map);
    return (
      ms: m['ms'] as int,
      codec: m['codec'] as String,
      sampleRate: (m['sampleRate'] as num).toDouble(),
      channels: m['channels'] as int,
      bytes: m['bytes'] as int,
    );
  }

  /// Cuts [startMs, endMs) out of [src] into an AAC .m4a at [dst].
  static Future<int> clip(String src, String dst, int startMs, int endMs) async {
    final m = Map<String, dynamic>.from(
      await _ch.invokeMethod('clip', {'src': src, 'dst': dst, 'start': startMs, 'end': endMs}) as Map,
    );
    return m['ms'] as int;
  }

  /// Recording CAF -> AAC m4a.
  static Future<void> finalize(String src, String dst) => _rec.invokeMethod('finalize', {'src': src, 'dst': dst});

  static PickedFile _picked(Object? o) {
    final m = Map<String, dynamic>.from(o as Map);
    return (path: m['path'] as String, name: m['name'] as String, ext: (m['ext'] as String? ?? '').toLowerCase());
  }

  /// Files picker for audio; copies are returned, the originals stay where they are.
  static Future<List<PickedFile>> pickAudio({String? dir}) async {
    final l = await _ch.invokeMethod<List<Object?>>('pickAudio', {'dir': ?dir}) ?? [];
    return [for (final o in l) _picked(o)];
  }

  static Future<PickedFile?> pickFile(List<String> types, {String? dir}) async {
    final o = await _ch.invokeMethod<Object?>('pickFile', {'types': types, 'dir': ?dir});
    return o == null ? null : _picked(o);
  }

  static Future<bool> saveToFiles(String path) async =>
      await _ch.invokeMethod<bool>('saveToFiles', {'path': path}) ?? false;

  /// Files opened in Voxlace from the Share menu / Files while Flutter wasn't listening yet.
  static Future<List<PickedFile>> takeIncoming() async {
    final l = await _ch.invokeMethod<List<Object?>>('takeIncoming') ?? [];
    return [for (final o in l) _picked(o)];
  }

  static Stream<List<PickedFile>> incoming() =>
      _incoming.receiveBroadcastStream().map((e) => [for (final o in e as List) _picked(o)]);

  static Future<void> dismissForTest() => _ch.invokeMethod('dismiss');

  /// UI tests only (compiled out of App Store builds): ends the process like iOS killing the app.
  static Future<void> exitForTest() => _ch.invokeMethod('exit');
}
