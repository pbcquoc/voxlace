final class TestSnapshot: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "voxlace/test", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(TestSnapshot(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "snapshot", let path = (call.arguments as? [String: Any])?["path"] as? String,
      let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
        .flatMap(\.windows).first(where: \.isKeyWindow)
    else {
      result(FlutterMethodNotImplemented)
      return
    }
    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    do {
      try image.pngData()?.write(to: URL(fileURLWithPath: path))
      result(nil)
    } catch {
      result(FlutterError(code: "write", message: error.localizedDescription, details: nil))
    }
  }
}
