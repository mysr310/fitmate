import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    // 冷启动：由「用其他应用打开 .fitbak」拉起时，文件 URL 在 connectionOptions 里
    for context in connectionOptions.urlContexts {
      handleIncomingURL(context.url)
    }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    // 运行中：再次通过外部应用打开备份文件
    for context in URLContexts {
      handleIncomingURL(context.url)
    }
  }

  private func handleIncomingURL(_ url: URL) {
    guard url.isFileURL else { return }
    BackupIntentHandler.shared.receive(url: url)
  }
}
