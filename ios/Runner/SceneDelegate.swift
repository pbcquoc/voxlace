import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  // Audio files opened in Voxlace from the Share menu or Files ("Open in…").
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    let urls = connectionOptions.urlContexts.map(\.url)
    if !urls.isEmpty { DispatchQueue.main.async { MediaPlugin.shared?.incoming(urls) } }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    MediaPlugin.shared?.incoming(URLContexts.map(\.url))
  }
}
