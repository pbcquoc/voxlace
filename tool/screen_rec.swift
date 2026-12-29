// Records a USB-connected iPhone's screen (like QuickTime) to a .mov.
// Usage: rec <out.mov> [seconds]   — stops on SIGINT/SIGTERM or after seconds.
import AVFoundation
import CoreMediaIO
import Foundation

var prop = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
var allow: UInt32 = 1
CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, UInt32(MemoryLayout<UInt32>.size), &allow)

let args = CommandLine.arguments
let out = URL(fileURLWithPath: args.count > 1 ? args[1] : "screen.mov")
let limit = args.count > 2 ? Double(args[2])! : 600
func find() -> AVCaptureDevice? {
  AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .muxed, position: .unspecified).devices.first
}
var dev: AVCaptureDevice?
for _ in 0..<40 { dev = find(); if dev != nil { break }; RunLoop.main.run(until: Date().addingTimeInterval(0.25)) }
guard let dev else { print("no iPhone screen device"); exit(1) }
print("device:", dev.localizedName)
let session = AVCaptureSession()
session.addInput(try! AVCaptureDeviceInput(device: dev))
let output = AVCaptureMovieFileOutput()
session.addOutput(output)
// Video only: the iPhone's audio track changes format when the app starts playing sound, which stops a muxed
// recording ("Recording Stopped"); the demo videos don't need it (previews get a silent track in ffmpeg).
for c in output.connections where c.inputPorts.contains(where: { $0.mediaType == .audio }) { c.isEnabled = false }
// The iPhone capture stream stops ("Recording Stopped") whenever the app on the phone starts audio playback, even with
// the audio connection disabled. Keep going: each stop starts a new part (<out>.partN.mov); on exit the parts are
// listed in <out>.parts.txt for ffmpeg's concat demuxer (tool/review_demo.sh joins them).
var part = 0
var parts: [URL] = []
var stopping = false
func partURL(_ n: Int) -> URL { n == 0 ? out : out.deletingPathExtension().appendingPathExtension("part\(n).mov") }
func writeList() {
  let list = parts.map { "file '\($0.path)'" }.joined(separator: "\n") + "\n"
  try? list.write(to: out.appendingPathExtension("parts.txt"), atomically: true, encoding: .utf8)
}
class D: NSObject, AVCaptureFileOutputRecordingDelegate {
  func fileOutput(_ o: AVCaptureFileOutput, didFinishRecordingTo u: URL, from c: [AVCaptureConnection], error: Error?) {
    if FileManager.default.fileExists(atPath: u.path) { parts.append(u) }
    print("saved", u.path, error?.localizedDescription ?? ""); fflush(stdout)
    if stopping { writeList(); exit(0) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
      if !session.isRunning { session.startRunning() }
      part += 1
      let next = partURL(part)
      try? FileManager.default.removeItem(at: next)
      output.startRecording(to: next, recordingDelegate: d)
      print("restarted part", part, Date().timeIntervalSince1970); fflush(stdout)
    }
  }
}
let d = D()
try? FileManager.default.removeItem(at: out)
print("auth video", AVCaptureDevice.authorizationStatus(for: .video).rawValue)
session.startRunning()
RunLoop.main.run(until: Date().addingTimeInterval(2))
print("running", session.isRunning, output.connections.map { $0.isActive })
output.startRecording(to: out, recordingDelegate: d)
print("recording", Date().timeIntervalSince1970); fflush(stdout)
let stop = {
  stopping = true
  if output.isRecording { output.stopRecording() } else { writeList(); exit(0) }
}
signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
let s1 = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main); s1.setEventHandler(handler: stop); s1.resume()
let s2 = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); s2.setEventHandler(handler: stop); s2.resume()
DispatchQueue.main.asyncAfter(deadline: .now() + limit, execute: stop)
dispatchMain()
