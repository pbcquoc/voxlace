import Foundation

/// Speech-to-text with tinyasr (github.com/dkaraush/tinyasr, GPL-3.0-or-later with an app-store exception):
/// INT4 Zipformer transducers, one "pack" file per language group (vi.tzf, en-ru-uk.tzf, ...), with punctuation,
/// capitals and word times. CPU only. Measured on the iPhone 12, 46 min FLEURS (store/benchmark.md):
/// Vietnamese 6.6% WER in 2.3 min, English 8.9% in 1.2 min, ~160 MB.
///
/// tinylid (in the same library) tells the languages apart in auto mode.
final class TinyAsr {
  private var packs: [String: OpaquePointer] = [:]  // pack path -> loaded models
  private var lid: OpaquePointer?
  private var lidPath = ""

  deinit { unload() }

  func unload() {
    for m in packs.values { tinyasr_free(m) }
    packs = [:]
    if let l = lid { tinylid_free(l) }
    lid = nil
    lidPath = ""
  }

  /// The models of one pack (cached; at most two packs stay loaded, ~50 MB each).
  func pack(_ path: String, vad: String, threads: Int) -> OpaquePointer? {
    if let m = packs[path] { return m }
    if packs.count >= 2 {
      for m in packs.values { tinyasr_free(m) }
      packs = [:]
    }
    var err = [CChar](repeating: 0, count: 512)
    guard let m = tinyasr_load_file(path, vad, &err, err.count) else {
      NSLog("tinyasr load %@: %@", path, String(cString: err))
      return nil
    }
    tinyasr_set_threads(m, UInt32(max(1, threads)))
    packs[path] = m
    return m
  }

  func loadLid(_ path: String, vad: String) -> Bool {
    if lid != nil && lidPath == path { return true }
    if let l = lid { tinylid_free(l) }
    lid = nil
    guard let data = FileManager.default.contents(atPath: path) else { return false }
    lid = data.withUnsafeBytes { tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, data.count) }
    guard let lid else { return false }
    if let v = FileManager.default.contents(atPath: vad) {
      _ = v.withUnsafeBytes { tinylid_set_vad(lid, $0.bindMemory(to: UInt8.self).baseAddress, v.count) }
    }
    tinylid_set_threads(lid, 2)
    lidPath = path
    return true
  }

  /// The likeliest of `candidates` (tinyasr codes; of spelling variants the first listed wins) for this audio and
  /// its probability among them, or nil when there is no speech.
  func detect(_ pcm: [Float], candidates: [String]) -> (lang: String, p: Float)? {
    guard let lid, !pcm.isEmpty else { return nil }
    var out = [CChar](repeating: 0, count: 32)
    var p: Float = 0
    let rc = pcm.withUnsafeBufferPointer {
      tinylid_detect(lid, $0.baseAddress, $0.count, candidates.joined(separator: ","), &out, out.count, &p)
    }
    return rc == 1 ? (String(cString: out), p) : nil
  }

  /// Language probabilities of the speech in `pcm` (Silero VAD keeps only the speech; its first 30 s count), the
  /// most likely `top`, by tinylid code ("vi", "zh", "ku-Sorani", "other"...), and seconds of speech heard.
  func probs(_ pcm: [Float], top: Int = 12) -> (probs: [String: Double], speech: Double)? {
    guard let lid, !pcm.isEmpty else { return nil }
    var speech = [Float](repeating: 0, count: pcm.count)
    let k = pcm.withUnsafeBufferPointer { a in speech.withUnsafeMutableBufferPointer { tinylid_speech(lid, a.baseAddress, a.count, $0.baseAddress) } }
    guard k > 0 else { return ([:], 0) }
    let n = Int(tinylid_num_languages(lid))
    var pr = [Float](repeating: 0, count: n)
    let rc = speech.withUnsafeBufferPointer { tinylid_predict_parallel(lid, $0.baseAddress, Int(k), 16000, 1, &pr) }
    guard rc == 0 else { return nil }
    var out: [String: Double] = [:]
    for i in (0..<n).sorted(by: { pr[$0] > pr[$1] }).prefix(top) {
      out[String(cString: tinylid_language(lid, UInt32(i)))] = Double(pr[i])
    }
    return (out, Double(k) / 16000)
  }

  struct Line {
    let t0: Int  // ms from the start of the audio given
    let t1: Int
    let text: String
  }

  /// One line per sentence-like piece tinyasr returns. Nil if the language isn't in the pack.
  func transcribe(_ m: OpaquePointer, _ pcm: [Float], lang: String, stop: () -> Bool) -> [Line]? {
    var err = [CChar](repeating: 0, count: 512)
    guard let f = tinyasr_file_new(m, lang, 0, &err, err.count) else {
      NSLog("tinyasr file %@: %@", lang, String(cString: err))
      return nil
    }
    defer { tinyasr_file_free(f) }
    var lines: [Line] = []
    func drain() {
      while let r = tinyasr_file_next(f) {
        guard let ws = (try? JSONSerialization.jsonObject(with: Data(String(cString: r).utf8))) as? [[String: Any]],
          !ws.isEmpty
        else { continue }
        var text = ""
        for w in ws {
          let t = (w["text"] as? String ?? "").replacingOccurrences(of: "\n", with: "")
          if t.isEmpty { continue }
          text += (text.isEmpty || (w["join"] as? Bool) == true ? "" : " ") + t
        }
        // tinyasr adds a Latin "." after a native full stop in some scripts ("…ました。.", "…သည်။."): drop it.
        text = text.replacingOccurrences(of: "([。！？｡।॥။።፧؟۔])\\.", with: "$1", options: .regularExpression)
          .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { continue }
        let t0 = ((ws.first?["start"] as? Double) ?? 0) * 1000
        let t1 = ((ws.last?["end"] as? Double) ?? 0) * 1000
        lines.append(Line(t0: Int(t0), t1: Int(max(t1, t0 + 200)), text: text))
      }
    }
    // Feed 5 s at a time so a cancel or a move to the background is noticed quickly.
    let step = 16000 * 5
    var i = 0
    while i < pcm.count {
      if stop() { return [] }
      let n = min(step, pcm.count - i)
      pcm.withUnsafeBufferPointer { tinyasr_file_push(f, $0.baseAddress! + i, n) }
      drain()
      i += n
    }
    tinyasr_file_finish(f)
    drain()
    return TinyAsr.joinPieces(lines)
  }

  private static let sentenceEnds: Set<Character> = [".", "?", "!", "…", "。", "？", "！", "।", "॥", "။", "።", "؟", "۔"]

  /// Scripts written without spaces between words.
  private static func noSpaces(_ c: Character?) -> Bool {
    guard let v = c?.unicodeScalars.first?.value else { return false }
    return (0x3040...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v) || (0xFF00...0xFFEF).contains(v)
      || (0x0E00...0x0EFF).contains(v) || (0x1000...0x109F).contains(v) || (0x1780...0x17FF).contains(v)
  }

  /// tinyasr ends a piece at every pause, also inside a sentence (a hesitation, a foreign name: "Công viên quốc gia" /
  /// "lít" / "Ve" / "lake có khu rừng…"). Join a piece to the previous one when that one doesn't end a sentence and
  /// the gap is short, up to ~30 s per line.
  static func joinPieces(_ lines: [Line]) -> [Line] {
    var out: [Line] = []
    for l in lines {
      if let p = out.last, let c = p.text.last, !sentenceEnds.contains(c), l.t0 - p.t1 < 2000, l.t1 - p.t0 <= 30000 {
        let sep = noSpaces(c) && noSpaces(l.text.first) ? "" : " "
        out[out.count - 1] = Line(t0: p.t0, t1: l.t1, text: p.text + sep + l.text)
      } else {
        out.append(l)
      }
    }
    return out
  }
}
