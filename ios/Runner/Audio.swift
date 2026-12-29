import AVFoundation
import Flutter
import MediaPlayer
import UIKit
import UniformTypeIdentifiers

/// One serial queue for AVAudioSession / recorder / player work (never block the main thread with it).
let audioQueue = DispatchQueue(label: "voxlace.audio", qos: .userInitiated)

/// True while a recording session is open (only touched on audioQueue). Playback keeps .playAndRecord then;
/// otherwise it switches to .playback, which uses both speakers at full volume and shows "Now Playing".
var recorderOpen = false

/// Channel "voxlace/rec" + events "voxlace/rec/events".
///   start {path}          -> records 24 kHz mono 16-bit PCM into a CAF file. CAF stays readable if the app is
///                            killed mid-recording (no header to patch at the end), so nothing is lost.
///   pause / resume        -> true if the recorder is now in that state
///   stop                  -> {ms}
///   status                -> {ms, db, recording, active}
///   finalize {src, dst}   -> converts the CAF to AAC .m4a, {ms}; the CAF is kept until this succeeds
/// Events: {type: interrupted} when a call / Siri / another app takes the microphone (iOS pauses the recorder),
///         {type: interruptionEnded}, {type: routeLost} when the input disappears.
final class RecorderPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var recorder: AVAudioRecorder?
  private var sink: FlutterEventSink?
  private var userPaused = false

  static func register(with registrar: FlutterPluginRegistrar) {
    let me = RecorderPlugin()
    registrar.addMethodCallDelegate(me, channel: FlutterMethodChannel(name: "voxlace/rec", binaryMessenger: registrar.messenger()))
    FlutterEventChannel(name: "voxlace/rec/events", binaryMessenger: registrar.messenger()).setStreamHandler(me)
    let nc = NotificationCenter.default
    nc.addObserver(me, selector: #selector(interruption(_:)), name: AVAudioSession.interruptionNotification, object: nil)
    nc.addObserver(me, selector: #selector(mediaReset), name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func emit(_ e: [String: Any]) { DispatchQueue.main.async { self.sink?(e) } }

  @objc private func interruption(_ n: Notification) {
    guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      let type = AVAudioSession.InterruptionType(rawValue: raw)
    else { return }
    audioQueue.async {
      guard self.recorder != nil else { return }
      if type == .began {
        self.recorder?.pause()
        self.emit(["type": "interrupted", "ms": self.ms()])
      } else {
        self.emit(["type": "interruptionEnded", "ms": self.ms()])
      }
    }
  }

  @objc private func mediaReset() {
    audioQueue.async {
      guard self.recorder != nil else { return }
      self.emit(["type": "interrupted", "ms": self.ms()])
    }
  }

  private func ms() -> Int { Int((recorder?.currentTime ?? 0) * 1000) }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    let reply: (Any?) -> Void = { v in DispatchQueue.main.async { result(v) } }
    switch call.method {
    case "permission":
      switch AVAudioApplication.shared.recordPermission {
      case .granted: result("granted")
      case .denied: result("denied")
      default:
        AVAudioApplication.requestRecordPermission { ok in reply(ok ? "granted" : "denied") }
      }
    case "start":
      guard let path = a["path"] as? String else { return result(nil) }
      audioQueue.async {
        do {
          let s = AVAudioSession.sharedInstance()
          try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
          try s.setActive(true)
          let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
          ]
          let r = try AVAudioRecorder(url: URL(fileURLWithPath: path), settings: settings)
          r.isMeteringEnabled = true
          guard r.record() else { throw NSError(domain: "rec", code: 1) }
          self.recorder = r
          self.userPaused = false
          recorderOpen = true
          reply(true)
        } catch {
          reply(FlutterError(code: "start", message: error.localizedDescription, details: nil))
        }
      }
    case "pause":
      audioQueue.async {
        self.recorder?.pause()
        self.userPaused = true
        reply(true)
      }
    case "resume":
      audioQueue.async {
        try? AVAudioSession.sharedInstance().setActive(true)
        let ok = self.recorder?.record() ?? false
        if ok { self.userPaused = false }
        reply(ok)
      }
    case "stop":
      audioQueue.async {
        let t = self.ms()
        self.recorder?.stop()
        self.recorder = nil
        recorderOpen = false
        let s = AVAudioSession.sharedInstance()
        try? s.setActive(false, options: .notifyOthersOnDeactivation)
        // Back to the playback category: .playAndRecord routes to the quieter bottom speaker only.
        try? s.setCategory(.playback, mode: .spokenAudio)
        reply(["ms": t])
      }
    case "status":
      audioQueue.async {
        guard let r = self.recorder else { return reply(["active": false]) }
        r.updateMeters()
        reply(["ms": self.ms(), "db": Double(r.averagePower(forChannel: 0)), "recording": r.isRecording, "active": true])
      }
    case "finalize":
      guard let src = a["src"] as? String, let dst = a["dst"] as? String else { return result(nil) }
      exportM4A(src: URL(fileURLWithPath: src), dst: URL(fileURLWithPath: dst), range: nil) { err, ms in
        reply(err == nil ? ["ms": ms] : FlutterError(code: "finalize", message: err, details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// Re-encodes (or cuts) audio into AAC .m4a. `range` in ms.
func exportM4A(src: URL, dst: URL, range: (Int, Int)?, done: @escaping (String?, Int) -> Void) {
  let asset = AVURLAsset(url: src)
  Task {
    do {
      let dur = try await asset.load(.duration)
      guard let ex = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
        return done("no export session", 0)
      }
      try? FileManager.default.removeItem(at: dst)
      var len = dur.seconds
      if let (a, b) = range {
        ex.timeRange = CMTimeRange(start: CMTime(value: CMTimeValue(a), timescale: 1000),
                                   end: CMTime(value: CMTimeValue(min(b, Int(dur.seconds * 1000))), timescale: 1000))
        len = Double(min(b, Int(dur.seconds * 1000)) - a) / 1000
      }
      try await ex.export(to: dst, as: .m4a)
      done(nil, Int(len * 1000))
    } catch {
      done(error.localizedDescription, 0)
    }
  }
}

/// Channel "voxlace/player" + events "voxlace/player/events".
///   load {path, title} -> {ms}; play; pause; seek {ms}; rate {rate}; position -> {ms, playing, duration}; unload
/// Shows the recording in Now Playing (Lock Screen, Control Center, Dynamic Island) with play/pause, ±10 s and
/// scrubbing, so playback that continues after leaving the app is visible and can be stopped from there.
/// Events: {type: state} when playback changed outside the app (remote command, call, headphones unplugged, end).
final class PlayerPlugin: NSObject, FlutterPlugin, FlutterStreamHandler, AVAudioPlayerDelegate {
  private var player: AVAudioPlayer?
  private var rate: Float = 1
  private var title = ""
  private var sink: FlutterEventSink?
  private var commandsOn = false

  static func register(with registrar: FlutterPluginRegistrar) {
    let me = PlayerPlugin()
    registrar.addMethodCallDelegate(me, channel: FlutterMethodChannel(name: "voxlace/player", binaryMessenger: registrar.messenger()))
    FlutterEventChannel(name: "voxlace/player/events", binaryMessenger: registrar.messenger()).setStreamHandler(me)
    let nc = NotificationCenter.default
    nc.addObserver(me, selector: #selector(interruption(_:)), name: AVAudioSession.interruptionNotification, object: nil)
    nc.addObserver(me, selector: #selector(routeChange(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func changed() {
    updateNowPlaying()
    DispatchQueue.main.async { self.sink?(["type": "state"]) }
  }

  @objc private func interruption(_ n: Notification) {
    guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      AVAudioSession.InterruptionType(rawValue: raw) == .began
    else { return }
    audioQueue.async {
      guard let p = self.player else { return }
      p.pause()
      self.changed()
    }
  }

  @objc private func routeChange(_ n: Notification) {
    // Headphones / Bluetooth gone: pause instead of suddenly playing out of the speaker.
    guard let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
      AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
    else { return }
    audioQueue.async {
      guard let p = self.player, p.isPlaying else { return }
      p.pause()
      self.changed()
    }
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    audioQueue.async { self.changed() }
  }

  private func play() -> Bool {
    let s = AVAudioSession.sharedInstance()
    if !recorderOpen && (s.category != .playback || s.mode != .spokenAudio) {
      try? s.setCategory(.playback, mode: .spokenAudio)
    }
    try? s.setActive(true)
    let ok = player?.play() ?? false
    enableCommands()
    updateNowPlaying()
    return ok
  }

  private func seek(_ sec: Double) {
    guard let p = player else { return }
    p.currentTime = max(0, min(p.duration, sec))
  }

  /// Only on audioQueue.
  private func updateNowPlaying() {
    guard let p = player else {
      DispatchQueue.main.async { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
      return
    }
    let info: [String: Any] = [
      MPMediaItemPropertyTitle: title,
      MPMediaItemPropertyArtist: "Voxlace",
      MPMediaItemPropertyPlaybackDuration: p.duration,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: p.currentTime,
      MPNowPlayingInfoPropertyPlaybackRate: p.isPlaying ? Double(rate) : 0.0,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(rate),
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
    ]
    let playing = p.isPlaying
    DispatchQueue.main.async {
      let c = MPNowPlayingInfoCenter.default()
      c.nowPlayingInfo = info
      c.playbackState = playing ? .playing : .paused
    }
  }

  private func enableCommands() {
    guard !commandsOn else { return }
    commandsOn = true
    let c = MPRemoteCommandCenter.shared()
    let run: (@escaping (AVAudioPlayer) -> Void) -> (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus = { f in
      { _ in
        audioQueue.async {
          guard let p = self.player else { return }
          f(p)
          self.changed()
        }
        return .success
      }
    }
    c.playCommand.addTarget(handler: run { _ in _ = self.play() })
    c.pauseCommand.addTarget(handler: run { $0.pause() })
    c.togglePlayPauseCommand.addTarget(handler: run { p in if p.isPlaying { p.pause() } else { _ = self.play() } })
    c.skipForwardCommand.preferredIntervals = [10]
    c.skipBackwardCommand.preferredIntervals = [10]
    c.skipForwardCommand.addTarget(handler: run { self.seek($0.currentTime + 10) })
    c.skipBackwardCommand.addTarget(handler: run { self.seek($0.currentTime - 10) })
    c.changePlaybackPositionCommand.addTarget { e in
      let to = (e as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? 0
      audioQueue.async {
        self.seek(to)
        self.changed()
      }
      return .success
    }
    for cmd in [c.nextTrackCommand, c.previousTrackCommand] { cmd.isEnabled = false }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    let reply: (Any?) -> Void = { v in DispatchQueue.main.async { result(v) } }
    audioQueue.async {
      switch call.method {
      case "load":
        do {
          let p = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: a["path"] as? String ?? ""))
          p.enableRate = true
          p.rate = self.rate
          p.delegate = self
          p.prepareToPlay()
          self.player?.stop()
          self.player = p
          self.title = a["title"] as? String ?? ""
          reply(["ms": Int(p.duration * 1000)])
        } catch {
          reply(FlutterError(code: "load", message: error.localizedDescription, details: nil))
        }
      case "play":
        reply(self.play())
      case "pause":
        self.player?.pause()
        self.updateNowPlaying()
        reply(nil)
      case "seek":
        self.seek(Double(a["ms"] as? Int ?? 0) / 1000)
        self.updateNowPlaying()
        reply(nil)
      case "rate":
        self.rate = Float(a["rate"] as? Double ?? 1)
        self.player?.rate = self.rate
        self.updateNowPlaying()
        reply(nil)
      case "position":
        guard let p = self.player else { return reply(["ms": 0, "playing": false, "duration": 0]) }
        reply(["ms": Int(p.currentTime * 1000), "playing": p.isPlaying, "duration": Int(p.duration * 1000)])
      #if PATROL_ENABLED
      case "session":
        // UI tests: what iOS was told (category/route and the Now Playing card).
        let s = AVAudioSession.sharedInstance()
        let outs = s.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ",")
        DispatchQueue.main.async {
          let c = MPNowPlayingInfoCenter.default()
          result([
            "category": s.category.rawValue, "mode": s.mode.rawValue, "outputs": outs,
            "title": c.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String ?? "",
            "state": c.playbackState == .playing ? "playing" : c.playbackState == .paused ? "paused" : "other",
            "volume": Double(s.outputVolume),
          ])
        }
      #endif
      case "unload":
        self.player?.stop()
        self.player = nil
        self.updateNowPlaying()
        if !recorderOpen { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        reply(nil)
      default:
        reply(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Channel "voxlace/media" + events "voxlace/media/incoming" (files opened from the Share menu / Files).
///   probe {path}                      -> {ms, codec, sampleRate, channels, bytes}
///   clip {src, dst, start, end}       -> {ms}
///   pickAudio {dir?}                  -> [{path, name}] copied into tmp/inbox (originals untouched)
///   pickFile {types: [ext], dir?}     -> {path, name} | nil
///   saveToFiles {path}                -> true if saved
///   takeIncoming                      -> [{path, name}] opened while Flutter wasn't listening
///   dismiss                           -> closes a presented controller (UI tests)
final class MediaPlugin: NSObject, FlutterPlugin, FlutterStreamHandler, UIDocumentPickerDelegate {
  static var shared: MediaPlugin?
  private var sink: FlutterEventSink?
  private var pending: [[String: String]] = []
  private var pendingPick: FlutterResult?
  private var pickMany = false
  private var pendingSave: FlutterResult?

  static func register(with registrar: FlutterPluginRegistrar) {
    let me = MediaPlugin()
    shared = me
    registrar.addMethodCallDelegate(me, channel: FlutterMethodChannel(name: "voxlace/media", binaryMessenger: registrar.messenger()))
    FlutterEventChannel(name: "voxlace/media/incoming", binaryMessenger: registrar.messenger()).setStreamHandler(me)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  /// From SceneDelegate: a file was opened in Voxlace ("Open in…" / Share menu).
  func incoming(_ urls: [URL]) {
    for u in urls {
      let scoped = u.startAccessingSecurityScopedResource()
      defer { if scoped { u.stopAccessingSecurityScopedResource() } }
      guard let copy = copyToInbox(u) else { continue }
      let item = ["path": copy.path, "name": u.deletingPathExtension().lastPathComponent, "ext": u.pathExtension]
      if let sink { sink([item]) } else { pending.append(item) }
    }
  }

  private func copyToInbox(_ u: URL) -> URL? {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inbox", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let dst = dir.appendingPathComponent(UUID().uuidString + "." + u.pathExtension.lowercased())
    do {
      try FileManager.default.copyItem(at: u, to: dst)
      return dst
    } catch { return nil }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    let reply: (Any?) -> Void = { v in DispatchQueue.main.async { result(v) } }
    switch call.method {
    case "probe":
      let url = URL(fileURLWithPath: a["path"] as? String ?? "")
      Task {
        let asset = AVURLAsset(url: url)
        do {
          let dur = try await asset.load(.duration)
          var codec = url.pathExtension.uppercased()
          var rate = 0.0
          var ch = 0
          if let track = try await asset.loadTracks(withMediaType: .audio).first,
            let desc = try await track.load(.formatDescriptions).first,
            let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee
          {
            rate = asbd.mSampleRate
            ch = Int(asbd.mChannelsPerFrame)
            codec = fourCC(asbd.mFormatID)
          }
          let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
          reply(["ms": Int(dur.seconds * 1000), "codec": codec, "sampleRate": rate, "channels": ch, "bytes": bytes])
        } catch {
          reply(FlutterError(code: "probe", message: error.localizedDescription, details: nil))
        }
      }
    case "clip":
      guard let src = a["src"] as? String, let dst = a["dst"] as? String, let s = a["start"] as? Int,
        let e = a["end"] as? Int
      else { return result(nil) }
      exportM4A(src: URL(fileURLWithPath: src), dst: URL(fileURLWithPath: dst), range: (s, e)) { err, ms in
        reply(err == nil ? ["ms": ms] : FlutterError(code: "clip", message: err, details: nil))
      }
    case "openSettings":
      if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
      result(nil)
    case "openUrl":
      if let s = a["url"] as? String, let u = URL(string: s) { UIApplication.shared.open(u) }
      result(nil)
    case "takeIncoming":
      result(pending)
      pending = []
    case "pickAudio":
      var types: [UTType] = [.audio, .mpeg4Audio, .mp3, .wav]
      if let m4a = UTType(filenameExtension: "m4a") { types.append(m4a) }
      present(types: types, many: true, dir: a["dir"] as? String, result: result)
    case "pickFile":
      let exts = a["types"] as? [String] ?? []
      present(types: exts.compactMap { UTType(filenameExtension: $0) }, many: false, dir: a["dir"] as? String, result: result)
    case "saveToFiles":
      guard let path = a["path"] as? String, pendingSave == nil, let top = topController() else {
        return result(FlutterError(code: "busy", message: nil, details: nil))
      }
      pendingSave = result
      let picker = UIDocumentPickerViewController(forExporting: [URL(fileURLWithPath: path)], asCopy: true)
      picker.delegate = self
      top.present(picker, animated: true)
    case "dismiss":
      if let top = topController(), top.presentingViewController != nil {
        top.dismiss(animated: true) { result(nil) }
      } else {
        result(nil)
      }
    #if PATROL_ENABLED
    case "exit":
      // UI test builds only: simulates iOS killing the app (acceptance test 3).
      exit(0)
    #endif
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func present(types: [UTType], many: Bool, dir: String?, result: @escaping FlutterResult) {
    guard pendingPick == nil, let top = topController() else {
      return result(FlutterError(code: "busy", message: nil, details: nil))
    }
    pendingPick = result
    pickMany = many
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.allowsMultipleSelection = many
    if let dir { picker.directoryURL = URL(fileURLWithPath: dir, isDirectory: true) }
    picker.delegate = self
    top.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if let r = pendingSave {
      pendingSave = nil
      return r(true)
    }
    guard let r = pendingPick else { return }
    pendingPick = nil
    let items: [[String: String]] = urls.compactMap { u in
      guard let c = copyToInbox(u) else { return nil }
      return ["path": c.path, "name": u.deletingPathExtension().lastPathComponent, "ext": u.pathExtension]
    }
    r(pickMany ? items : items.first)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if let r = pendingSave {
      pendingSave = nil
      r(false)
    }
    if let r = pendingPick {
      pendingPick = nil
      r(pickMany ? [] : nil)
    }
  }
}

func fourCC(_ id: AudioFormatID) -> String {
  switch id {
  case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: return "AAC"
  case kAudioFormatMPEGLayer3: return "MP3"
  case kAudioFormatLinearPCM: return "PCM"
  case kAudioFormatAppleLossless: return "ALAC"
  case kAudioFormatOpus: return "Opus"
  case kAudioFormatFLAC: return "FLAC"
  default:
    let b = [24, 16, 8, 0].map { UInt8((id >> $0) & 0xff) }
    return String(bytes: b, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? "?"
  }
}
