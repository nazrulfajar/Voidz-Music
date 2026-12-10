import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    #if os(iOS)
    markDataDirectoriesExcludedFromBackup()
    #endif
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Keeps re-creatable app data out of iCloud/iTunes backups.
  ///
  /// Downloads, lyrics and the queue database can be fetched again, so
  /// backing them up only burns the user's iCloud quota.
  private func markDataDirectoriesExcludedFromBackup() {
    let fileManager = FileManager.default
    let directories: [FileManager.SearchPathDirectory] = [
      .applicationSupportDirectory,
      .documentDirectory,
    ]
    for directory in directories {
      guard
        let url = fileManager.urls(for: directory, in: .userDomainMask).first
      else { continue }
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      var mutableURL = url
      try? mutableURL.setResourceValues(values)
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
