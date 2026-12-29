import 'dart:async';

import 'package:flutter/services.dart';

/// Native speech engine (ios/Runner/Asr.swift): tinyasr for every language, tinylid to tell VI from EN in auto mode.
class Asr {
  Asr._();
  static final instance = Asr._();

  static const _ch = MethodChannel('voxlace/asr');
  static const _ev = EventChannel('voxlace/asr/events');

  Stream<Map<String, dynamic>>? _events;

  /// Every event from the engine: {job, type, ...}.
  Stream<Map<String, dynamic>> get events =>
      _events ??= _ev.receiveBroadcastStream().map((e) => Map<String, dynamic>.from(e as Map)).asBroadcastStream();

  /// Starts (or continues, if [partial] already has chunks) a job. Results stream through [events].
  /// [packs]: language code -> pack file; with [lang] 'auto', tinylid ([lid]) picks among them per chunk.
  Future<void> start({
    required String job,
    required String audio,
    required String partial,
    required String lang,
    required Map<String, String> packs,
    required String vad,
    String? lid,
    double chunkSec = 120,
    int threads = 2,
  }) => _ch.invokeMethod('start', {
    'job': job,
    'audio': audio,
    'partial': partial,
    'lang': lang,
    'packs': packs,
    'candidates': packs.keys.toList(), // insertion order: tinylid takes the first of spelling variants
    'vad': vad,
    'lid': ?lid,
    'chunkSec': chunkSec,
    'threads': threads,
  });

  /// Language probabilities of the start of [audio] by tinylid code (top 12) and seconds of speech heard.
  Future<({Map<String, double> probs, double speech})> detect({
    required String audio,
    required String lid,
    required String vad,
  }) async {
    final m = Map<String, dynamic>.from(
      await _ch.invokeMethod('detect', {'audio': audio, 'lid': lid, 'vad': vad}) as Map,
    );
    final probs = {
      for (final e in Map<String, dynamic>.from(m['probs'] as Map? ?? {}).entries) e.key: (e.value as num).toDouble(),
    };
    return (probs: probs, speech: (m['speech'] as num? ?? 0).toDouble());
  }

  Future<void> cancel() => _ch.invokeMethod('cancel');
  Future<void> unload() => _ch.invokeMethod('unload');
  Future<bool> running() async => await _ch.invokeMethod<bool>('running') ?? false;

  Future<({int footprint, int available})> memory() async {
    final m = Map<String, dynamic>.from(await _ch.invokeMethod('memory') as Map);
    return (footprint: m['footprint'] as int, available: m['available'] as int);
  }
}
