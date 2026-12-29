import AVFoundation
import Flutter
import UIKit

/// On-device speech-to-text with tinyasr (TinyAsr.swift).
///
/// Channel "voxlace/asr":
///   start {job, audio, partial, lang: <tinyasr code>|auto, packs: {code: pack path}, candidates?: [code] (auto: the
///          languages to choose from, in order; spelling variants: the first wins), lid, vad, chunkSec?, threads?}
///   detect {audio, lid, vad, seconds?} -> {probs: {tinylid code: p} (top 12), speech: seconds of speech}: the
///          language of the start of a recording (its first 30 s of speech), to pre-select it or suggest its pack
///   cancel                      -> stops the running job (the chunks already written stay on disk)
///   unload                      -> frees the models
///   models                      -> {dir, vi, en, lid, vad}: the packs bundled with the app
///   memory                      -> {footprint, available} bytes
///   noBackup {path}             -> excludes a downloaded pack from iCloud/device backups (it can be downloaded again)
/// Events "voxlace/asr/events":
///   {job, type: loading|loaded|progress|chunk|done|cancelled|interrupted|error, ...}
///
/// Work is split into ~2 min chunks cut at the quietest 100 ms near the boundary. Every finished chunk is appended
/// to `partial` (JSON lines: {"start","end","lang","segs":[[t0,t1,text,p]]}, times in ms) and fsync'ed, so if iOS
/// kills the app the next `start` with the same `partial` continues after the last chunk. Going to the background
/// stops the job after the current 5 s step and sends `interrupted`; Dart starts it again on resume.
final class AsrPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private let queue = DispatchQueue(label: "voxlace.asr", qos: .userInitiated)
  private let engine = TinyEngine()
  private var running = false
  private var bgTask: UIBackgroundTaskIdentifier = .invalid

  static func register(with registrar: FlutterPluginRegistrar) {
    let me = AsrPlugin()
    let channel = FlutterMethodChannel(name: "voxlace/asr", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(me, channel: channel)
    FlutterEventChannel(name: "voxlace/asr/events", binaryMessenger: registrar.messenger()).setStreamHandler(me)
    NotificationCenter.default.addObserver(
      me, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func emit(_ e: [String: Any]) {
    DispatchQueue.main.async { self.sink?(e) }
  }

  @objc private func didEnterBackground() {
    guard running else { return }
    engine.interrupt = true
    // A little time to write the state cleanly.
    bgTask = UIApplication.shared.beginBackgroundTask(withName: "asr-stop") { [weak self] in self?.endBg() }
  }

  private func endBg() {
    if bgTask != .invalid {
      UIApplication.shared.endBackgroundTask(bgTask)
      bgTask = .invalid
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "start":
      guard !running, let job = a["job"] as? String, let audio = a["audio"] as? String,
        let partial = a["partial"] as? String, let packs = a["packs"] as? [String: String],
        let vad = a["vad"] as? String
      else {
        result(FlutterError(code: "busy", message: "already running or bad args", details: nil))
        return
      }
      let opts = AsrOptions(
        lang: a["lang"] as? String ?? "auto", packs: packs,
        candidates: (a["candidates"] as? [String]).flatMap { $0.isEmpty ? nil : $0 } ?? packs.keys.sorted(),
        lid: a["lid"] as? String, vad: vad,
        chunkSec: a["chunkSec"] as? Double ?? 120, threads: a["threads"] as? Int ?? 2)
      running = true
      engine.cancel = false
      engine.interrupt = false
      UIApplication.shared.isIdleTimerDisabled = true
      result(nil)
      queue.async {
        let r = self.engine.run(job: job, audio: audio, partial: partial, opts: opts) { self.emit($0) }
        DispatchQueue.main.async {
          self.running = false
          UIApplication.shared.isIdleTimerDisabled = false
          self.sink?(r)
          self.endBg()
        }
      }
    case "detect":
      guard let audio = a["audio"] as? String, let lid = a["lid"] as? String, let vad = a["vad"] as? String
      else { return result(FlutterError(code: "args", message: nil, details: nil)) }
      let secs = a["seconds"] as? Double ?? 90
      queue.async {
        let r = self.engine.detect(audio: audio, lid: lid, vad: vad, seconds: secs)
        DispatchQueue.main.async { result(r) }
      }
    case "cancel":
      engine.cancel = true
      result(nil)
    case "unload":
      queue.async {
        self.engine.unload()
        DispatchQueue.main.async { result(nil) }
      }
    case "models":
      let dir = Bundle.main.resourcePath.map { "\($0)/tinyasr" } ?? ""
      func f(_ n: String) -> String? {
        let p = "\(dir)/\(n)"
        return FileManager.default.fileExists(atPath: p) ? p : nil
      }
      var out: [String: Any] = ["dir": dir]
      out["vi"] = f("vi.tzf")
      out["en"] = f("en-ru-uk.tzf")
      out["lid"] = f("tinylid.bin")
      out["vad"] = f("silero_vad.onnx")
      result(out)
    case "noBackup":
      guard let path = a["path"] as? String else { return result(false) }
      var url = URL(fileURLWithPath: path)
      var v = URLResourceValues()
      v.isExcludedFromBackup = true
      result((try? url.setResourceValues(v)) != nil)
    case "memory":
      result(["footprint": memoryFootprint(), "available": os_proc_available_memory()])
    case "running":
      result(running)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

struct AsrOptions {
  /// A tinyasr language code ("vi", "en", "zh-Hans", "ku-Sorani", ...) or "auto" (tinylid picks among `packs`).
  var lang: String
  /// Language code -> pack file holding it.
  var packs: [String: String]
  /// Auto: the codes tinylid chooses from, in order.
  var candidates: [String]
  var lid: String?
  var vad: String
  var chunkSec: Double
  var threads: Int
}

func memoryFootprint() -> UInt64 {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
  let kr = withUnsafeMutablePointer(to: &info) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  return kr == KERN_SUCCESS ? info.phys_footprint : 0
}

/// Lines already written to a partial file (a torn last line from a kill is ignored).
func readPartial(_ path: String) -> [[String: Any]] {
  guard let data = FileManager.default.contents(atPath: path), let s = String(data: data, encoding: .utf8) else {
    return []
  }
  return s.split(separator: "\n").compactMap {
    (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any]
  }
}

final class TinyEngine {
  let asr = TinyAsr()
  var cancel = false
  var interrupt = false
  private var peak: UInt64 = 0

  func unload() { asr.unload() }

  /// Language probabilities of the first `seconds` of a file.
  func detect(audio: String, lid: String, vad: String, seconds: Double) -> [String: Any] {
    guard asr.loadLid(lid, vad: vad),
      let file = try? AVAudioFile(forReading: URL(fileURLWithPath: audio)),
      let pcm = readPCM(file, from: 0, seconds: seconds), rmsDb(pcm) >= -70,
      let r = asr.probs(pcm)
    else { return ["probs": [String: Double](), "speech": 0.0] }
    return ["probs": r.probs, "speech": r.speech]
  }

  private func sample() {
    let m = memoryFootprint()
    if m > peak { peak = m }
  }

  func run(job: String, audio: String, partial: String, opts: AsrOptions,
           emit: @escaping ([String: Any]) -> Void) -> [String: Any] {
    let wall = Date()
    peak = memoryFootprint()
    func fail(_ msg: String) -> [String: Any] { ["job": job, "type": "error", "message": msg] }

    let file: AVAudioFile
    do { file = try AVAudioFile(forReading: URL(fileURLWithPath: audio)) } catch {
      return fail("open: \(error.localizedDescription)")
    }
    let totalSec = Double(file.length) / file.processingFormat.sampleRate
    let done = readPartial(partial)
    var pos = (done.compactMap { $0["end"] as? Double }.max() ?? 0) / 1000
    guard pos < totalSec - 0.5 else {
      return ["job": job, "type": "done", "wallMs": 0, "asrMs": 0, "peak": peak, "durationMs": Int(totalSec * 1000)]
    }

    emit(["job": job, "type": "loading"])
    let t = Date()
    let auto = opts.lang == "auto"
    if auto {
      guard let lid = opts.lid, asr.loadLid(lid, vad: opts.vad) else { return fail("model") }
    } else {
      guard let p = opts.packs[opts.lang], asr.pack(p, vad: opts.vad, threads: opts.threads) != nil else {
        return fail("model")
      }
    }
    sample()
    emit(["job": job, "type": "loaded", "ms": Int(Date().timeIntervalSince(t) * 1000)])

    let out = FileHandle(forWritingAtPath: partial) ?? {
      FileManager.default.createFile(atPath: partial, contents: nil)
      return FileHandle(forWritingAtPath: partial)!
    }()
    out.seekToEndOfFile()
    defer { try? out.close() }

    var asrMs = 0
    var lastLang = auto ? (done.last?["lang"] as? String ?? "") : opts.lang
    while pos < totalSec - 0.5 {
      if cancel { return ["job": job, "type": "cancelled", "pos": Int(pos * 1000)] }
      if interrupt { return ["job": job, "type": "interrupted", "pos": Int(pos * 1000)] }
      // Read the chunk plus a look-ahead, then cut at the quietest point near the nominal end.
      let look = 15.0
      let remaining = totalSec - pos
      let take = remaining <= opts.chunkSec + 20 ? remaining : opts.chunkSec + look
      guard var pcm = readPCM(file, from: pos, seconds: take) else { return fail("decode at \(pos)") }
      if take < remaining {
        let cut = quietestCut(pcm, around: opts.chunkSec, window: look)
        pcm.removeSubrange(cut..<pcm.count)
      }
      let chunkSec = Double(pcm.count) / 16000
      let chunkStart = pos
      sample()

      let t0 = Date()
      var lang = opts.lang
      var lines: [TinyAsr.Line] = []
      if rmsDb(pcm) < -70 {
        if auto { lang = "" }  // silence: nothing to hear
      } else {
        if auto {
          lang = asr.detect(pcm, candidates: opts.candidates)?.lang ?? lastLang
          if lang.isEmpty || opts.packs[lang] == nil { lang = opts.candidates.first(where: { opts.packs[$0] != nil }) ?? "" }
        }
        emit(["job": job, "type": "progress", "value": min(1, pos / totalSec), "pos": Int(pos * 1000),
              "mem": memoryFootprint()])
        guard let path = opts.packs[lang], let m = asr.pack(path, vad: opts.vad, threads: opts.threads) else {
          return fail("model")
        }
        var fed = 0.0
        guard let r = asr.transcribe(m, pcm, lang: lang, stop: {
          fed += 5
          let v = min(1, (chunkStart + min(fed, chunkSec)) / totalSec)
          emit(["job": job, "type": "progress", "value": v, "pos": Int(v * totalSec * 1000), "mem": memoryFootprint()])
          return self.cancel || self.interrupt
        }) else { return fail("tinyasr failed at \(Int(pos))s") }
        lines = r
      }
      asrMs += Int(Date().timeIntervalSince(t0) * 1000)
      sample()
      if cancel { return ["job": job, "type": "cancelled", "pos": Int(pos * 1000)] }
      if interrupt { return ["job": job, "type": "interrupted", "pos": Int(pos * 1000)] }

      let startMs = Int(chunkStart * 1000)
      let endMs = Int((chunkStart + chunkSec) * 1000)
      let rows: [[Any]] = lines.map { [startMs + $0.t0, min(startMs + $0.t1, endMs), $0.text, 1] }
      let line: [String: Any] = ["start": startMs, "end": endMs, "lang": lang, "segs": rows,
                                 "ms": Int(Date().timeIntervalSince(t0) * 1000)]
      if let d = try? JSONSerialization.data(withJSONObject: line) {
        out.write(d)
        out.write(Data("\n".utf8))
        try? out.synchronize()
      }
      if !lang.isEmpty { lastLang = lang }
      pos = chunkStart + chunkSec
      emit(["job": job, "type": "chunk", "start": startMs, "end": endMs, "lang": lang, "count": rows.count,
            "value": min(1, pos / totalSec)])
    }
    return ["job": job, "type": "done", "wallMs": Int(Date().timeIntervalSince(wall) * 1000), "asrMs": asrMs,
            "retries": 0, "peak": peak, "durationMs": Int(totalSec * 1000)]
  }
}

func rmsDb(_ pcm: [Float]) -> Float {
  guard !pcm.isEmpty else { return -100 }
  var e: Float = 0
  var i = 0
  while i < pcm.count {
    e += pcm[i] * pcm[i]
    i += 4
  }
  return 10 * log10(max(e / Float((pcm.count + 3) / 4), 1e-10))
}

/// 16 kHz mono float samples from any file AVFoundation can read (m4a, mp3, wav, caf…).
func readPCM(_ file: AVAudioFile, from sec: Double, seconds: Double) -> [Float]? {
  let fmt = file.processingFormat
  let start = AVAudioFramePosition(sec * fmt.sampleRate)
  guard start < file.length else { return [] }
  let n = AVAudioFrameCount(min(Double(file.length - start), seconds * fmt.sampleRate))
  guard let inBuf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n) else { return nil }
  do {
    file.framePosition = start
    try file.read(into: inBuf, frameCount: n)
  } catch { return nil }
  guard let outFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
    let conv = AVAudioConverter(from: fmt, to: outFmt)
  else { return nil }
  conv.downmix = true
  let cap = AVAudioFrameCount(Double(inBuf.frameLength) * 16000 / fmt.sampleRate) + 4096
  guard let outBuf = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: cap) else { return nil }
  var given = false
  var err: NSError?
  conv.convert(to: outBuf, error: &err) { _, status in
    if given {
      status.pointee = .endOfStream
      return nil
    }
    given = true
    status.pointee = .haveData
    return inBuf
  }
  if err != nil { return nil }
  guard let ch = outBuf.floatChannelData?[0] else { return nil }
  return Array(UnsafeBufferPointer(start: ch, count: Int(outBuf.frameLength)))
}

/// Sample index of the quietest 100 ms frame within ±window seconds of `around` seconds.
func quietestCut(_ pcm: [Float], around: Double, window: Double) -> Int {
  let frame = 1600
  let lo = max(0, Int((around - window) * 16000) / frame)
  let hi = min(pcm.count / frame - 1, Int((around + window) * 16000) / frame)
  guard hi > lo else { return min(pcm.count, Int(around * 16000)) }
  var best = Float.greatestFiniteMagnitude
  var bestI = lo
  for f in lo...hi {
    var e: Float = 0
    var j = f * frame
    let end = j + frame
    while j < end {
      e += pcm[j] * pcm[j]
      j += 4
    }
    if e < best {
      best = e
      bestI = f
    }
  }
  return bestI * frame + frame / 2
}
