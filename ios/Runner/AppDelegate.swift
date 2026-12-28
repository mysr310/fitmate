import Flutter
import UIKit

/// 接收微信/文件 App「用其他应用打开 .fitbak」的文件 URL：
/// 复制到应用缓存目录后，通过 fitmate/backup_intent 通道交给 Dart 侧
/// 走恢复确认流程（对应 Android 端 MainActivity.kt 的高3）。
final class BackupIntentHandler {
  static let shared = BackupIntentHandler()

  private var channel: FlutterMethodChannel?
  private var pendingPath: String?
  private var dartReady = false

  private init() {}

  /// 在 Flutter 引擎初始化完成后建立与 Dart 侧同名的方法通道
  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(
      name: "fitmate/backup_intent",
      binaryMessenger: messenger
    )
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "getInitialBackupPath":
        // Dart 已注册好回调：标记就绪并交出待处理文件（对应安卓端的冷启动拉取）
        self.dartReady = true
        let path = self.pendingPath
        self.pendingPath = nil
        result(path)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  /// 收到外部文件 URL：security-scoped 资源必须当场读取并复制到缓存
  func receive(url: URL) {
    let scoped = url.startAccessingSecurityScopedResource()
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let cached = Self.copyToCache(from: url)
      DispatchQueue.main.async {
        if scoped {
          url.stopAccessingSecurityScopedResource()
        }
        if let cached = cached {
          self?.deliver(path: cached)
        }
      }
    }
  }

  private func deliver(path: String) {
    if dartReady, let channel = channel {
      channel.invokeMethod("onBackupFile", arguments: path)
    } else {
      // Dart 尚未就绪：先缓存，由 getInitialBackupPath 取走
      pendingPath = path
    }
  }

  /// 流式复制到应用缓存目录；空文件或超过 200MB 拒绝（与 Android 端 R4-N5 一致）
  private static func copyToCache(from url: URL) -> String? {
    let maxSize = 200 * 1024 * 1024
    let cacheDir = FileManager.default.urls(
      for: .cachesDirectory,
      in: .userDomainMask
    )[0]
    let out = cacheDir.appendingPathComponent("received_backup.fitbak")
    _ = FileManager.default.createFile(atPath: out.path, contents: nil)
    do {
      let input = try FileHandle(forReadingFrom: url)
      defer { try? input.close() }
      let output = try FileHandle(forWritingTo: out)
      defer { try? output.close() }
      var total = 0
      while true {
        let chunk = try input.read(upToCount: 64 * 1024) ?? Data()
        if chunk.isEmpty { break }
        total += chunk.count
        if total > maxSize {
          try? output.close()
          try? FileManager.default.removeItem(at: out)
          return nil
        }
        try output.write(contentsOf: chunk)
      }
      if total == 0 {
        try? output.close()
        try? FileManager.default.removeItem(at: out)
        return nil
      }
      return out.path
    } catch {
      try? FileManager.default.removeItem(at: out)
      NSLog("[FitMate] read backup file failed: %@", String(describing: error))
      return nil
    }
  }
}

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
    BackupIntentHandler.shared.attach(
      messenger: engineBridge.applicationRegistrar.messenger()
    )
  }
}
