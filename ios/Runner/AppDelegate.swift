import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let reg = engineBridge.pluginRegistry
    if let r = reg.registrar(forPlugin: "AsrPlugin") { AsrPlugin.register(with: r) }
    if let r = reg.registrar(forPlugin: "RecorderPlugin") { RecorderPlugin.register(with: r) }
    if let r = reg.registrar(forPlugin: "PlayerPlugin") { PlayerPlugin.register(with: r) }
    if let r = reg.registrar(forPlugin: "MediaPlugin") { MediaPlugin.register(with: r) }
    if let r = reg.registrar(forPlugin: "TestSnapshot") { TestSnapshot.register(with: r) }
  }
}

func topController() -> UIViewController? {
  let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    .flatMap(\.windows).first(where: \.isKeyWindow)
  var top = window?.rootViewController
  while let presented = top?.presentedViewController { top = presented }
  return top
}
