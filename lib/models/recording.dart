/// A recording (made in the app or imported) and its transcript.
enum Source { recorded, imported, sample }

enum TxState { none, queued, running, paused, done, failed }

/// Language the user chose for transcription. `auto` lets the engine pick Vietnamese or English per chunk.
/// Transcription language: a tinyasr code ("vi", "en", "ja", "zh-Hans", ...; lib/services/languages.dart) or "auto"
/// (Vietnamese or English, picked per chunk).
extension type const TxLang(String name) {
  static const vi = TxLang('vi');
  static const en = TxLang('en');
  static const auto = TxLang('auto');
}

class Marker {
  Marker(this.ms, [this.label = '']);
  int ms;
  String label;

  Map<String, dynamic> toJson() => {'ms': ms, 'label': label};
  factory Marker.fromJson(Map<String, dynamic> j) => Marker(j['ms'] as int, j['label'] as String? ?? '');
}

class Recording {
  Recording({
    required this.id,
    required this.title,
    required this.created,
    required this.audioFile,
    this.source = Source.recorded,
    this.durationMs = 0,
    this.codec = '',
    this.ext = '',
    this.sampleRate = 0,
    this.channels = 0,
    this.bytes = 0,
    this.origName,
    List<Marker>? markers,
    this.txState = TxState.none,
    this.txLang = TxLang.auto,
    this.txProgress = 0,
    this.txError,
    this.interrupted = false,
    this.recovered = false,
    this.free = false,
    Map<String, String>? speakers,
  }) : markers = markers ?? [],
       speakers = speakers ?? {};

  final String id;
  String title;
  final DateTime created;

  /// File name inside the recording's folder. Imported files keep their original bytes and extension.
  String audioFile;
  Source source;
  int durationMs;
  String codec;
  String ext;
  double sampleRate;
  int channels;
  int bytes;
  String? origName;
  List<Marker> markers;
  TxState txState;
  TxLang txLang;
  double txProgress;
  String? txError;

  /// Recording was paused by a call or another app (shown until the user dismisses it).
  bool interrupted;

  /// Recording was rescued after the app was closed mid-recording.
  bool recovered;

  /// The one recording a free user may transcribe.
  bool free;

  /// Manual speaker labels: key (e.g. "1") -> name.
  Map<String, String> speakers;

  bool get hasTranscript => txState == TxState.done;

  /// Display format, e.g. "M4A · AAC".
  String get formatLabel {
    final e = ext.toUpperCase();
    if (codec.isEmpty || codec == e) return e;
    return '$e · $codec';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'created': created.toIso8601String(),
    'audioFile': audioFile,
    'source': source.name,
    'durationMs': durationMs,
    'codec': codec,
    'ext': ext,
    'sampleRate': sampleRate,
    'channels': channels,
    'bytes': bytes,
    'origName': origName,
    'markers': [for (final m in markers) m.toJson()],
    'txState': txState.name,
    'txLang': txLang.name,
    'txProgress': txProgress,
    'txError': txError,
    'interrupted': interrupted,
    'recovered': recovered,
    'free': free,
    'speakers': speakers,
  };

  factory Recording.fromJson(Map<String, dynamic> j) => Recording(
    id: j['id'] as String,
    title: j['title'] as String,
    created: DateTime.parse(j['created'] as String),
    audioFile: j['audioFile'] as String,
    source: Source.values.byName(j['source'] as String? ?? 'recorded'),
    durationMs: j['durationMs'] as int? ?? 0,
    codec: j['codec'] as String? ?? '',
    ext: j['ext'] as String? ?? '',
    sampleRate: (j['sampleRate'] as num?)?.toDouble() ?? 0,
    channels: j['channels'] as int? ?? 0,
    bytes: j['bytes'] as int? ?? 0,
    origName: j['origName'] as String?,
    markers: [for (final m in (j['markers'] as List? ?? [])) Marker.fromJson(Map<String, dynamic>.from(m as Map))],
    txState: TxState.values.byName(j['txState'] as String? ?? 'none'),
    txLang: TxLang(j['txLang'] as String? ?? 'auto'),
    txProgress: (j['txProgress'] as num?)?.toDouble() ?? 0,
    txError: j['txError'] as String?,
    interrupted: j['interrupted'] as bool? ?? false,
    recovered: j['recovered'] as bool? ?? false,
    free: j['free'] as bool? ?? false,
    speakers: Map<String, String>.from(j['speakers'] as Map? ?? {}),
  );
}

/// One transcript line with its time range in the audio.
class Segment {
  Segment({
    required this.t0,
    required this.t1,
    required this.text,
    this.lang = '',
    this.p = 1,
    this.speaker,
    this.starred = false,
    this.edited = false,
  });

  int t0;
  int t1;
  String text;
  String lang;

  /// Mean token probability from the recogniser (low = worth checking).
  double p;
  String? speaker;
  bool starred;
  bool edited;

  Map<String, dynamic> toJson() => {
    't0': t0,
    't1': t1,
    'text': text,
    'lang': lang,
    'p': p,
    if (speaker != null) 'speaker': speaker,
    if (starred) 'starred': true,
    if (edited) 'edited': true,
  };

  factory Segment.fromJson(Map<String, dynamic> j) => Segment(
    t0: j['t0'] as int,
    t1: j['t1'] as int,
    text: j['text'] as String,
    lang: j['lang'] as String? ?? '',
    p: (j['p'] as num?)?.toDouble() ?? 1,
    speaker: j['speaker'] as String?,
    starred: j['starred'] as bool? ?? false,
    edited: j['edited'] as bool? ?? false,
  );
}
