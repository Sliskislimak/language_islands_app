import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pendingAudioPickerResult: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PipManager") {
      PipManager.shared.register(with: registrar.messenger())
    }

    if let audioRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "AudioPicker") {
      let channel = FlutterMethodChannel(
        name: "language_islands/audio_picker",
        binaryMessenger: audioRegistrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        if call.method == "pickAudioFile" {
          self.presentAudioDocumentPicker(result: result)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func completePendingAudioPickerResult(_ value: Any?) {
    guard let callback = pendingAudioPickerResult else { return }
    pendingAudioPickerResult = nil
    callback(value)
  }

  private func topMostViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    let keyWindow = scenes
      .flatMap { $0.windows }
      .first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
    var top = keyWindow?.rootViewController ?? self.window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  private func presentAudioDocumentPicker(result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(nil)
        return
      }
      if self.pendingAudioPickerResult != nil {
        self.completePendingAudioPickerResult(nil)
      }
      guard let presenter = self.topMostViewController() else {
        result(
          FlutterError(
            code: "NO_VIEW_CONTROLLER",
            message: "Nie znaleziono aktywnego widoku iOS do otwarcia okna Pliki.",
            details: nil
          )
        )
        return
      }

      self.pendingAudioPickerResult = result
      let types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav]
      let picker = UIDocumentPickerViewController(
        forOpeningContentTypes: types,
        asCopy: true
      )
      picker.delegate = self
      picker.allowsMultipleSelection = false
      presenter.present(picker, animated: true, completion: nil)
    }
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    guard let sourceURL = urls.first else {
      completePendingAudioPickerResult(nil)
      return
    }

    let accessed = sourceURL.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        sourceURL.stopAccessingSecurityScopedResource()
      }
    }

    do {
      let destPath = try copyPickedAudioToAccentClips(from: sourceURL)
      completePendingAudioPickerResult(destPath)
    } catch {
      completePendingAudioPickerResult(
        FlutterError(
          code: "COPY_FAILED",
          message: "Nie udało się zapisać wybranego pliku audio: \(error.localizedDescription)",
          details: nil
        )
      )
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    completePendingAudioPickerResult(nil)
  }

  private func copyPickedAudioToAccentClips(from sourceURL: URL) throws -> String {
    let fm = FileManager.default
    let docsURL = try fm.url(
      for: .documentDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    let clipsDir = docsURL.appendingPathComponent("accent_clips", isDirectory: true)
    try fm.createDirectory(at: clipsDir, withIntermediateDirectories: true, attributes: nil)

    let rawExt = sourceURL.pathExtension.lowercased()
    let allowedExts: Set<String> = ["mp3", "m4a", "wav"]
    let ext = allowedExts.contains(rawExt) ? rawExt : "mp3"

    let rawStem = sourceURL.deletingPathExtension().lastPathComponent
    let slug = sanitizeAsciiSlug(rawStem)
    let unixMs = Int64(Date().timeIntervalSince1970 * 1000.0)
    let fileName = "custom_\(slug)_\(unixMs).\(ext)"
    let destURL = clipsDir.appendingPathComponent(fileName)

    if fm.fileExists(atPath: destURL.path) {
      try fm.removeItem(at: destURL)
    }
    try fm.copyItem(at: sourceURL, to: destURL)
    return destURL.path
  }

  private func sanitizeAsciiSlug(_ input: String) -> String {
    let latinized = input
      .applyingTransform(.toLatin, reverse: false)?
      .applyingTransform(.stripDiacritics, reverse: false) ?? input
    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
    )
    var scalars = String.UnicodeScalarView()
    var lastWasUnderscore = false
    for scalar in latinized.unicodeScalars {
      if allowed.contains(scalar) {
        scalars.append(scalar)
        lastWasUnderscore = (scalar == "_")
      } else if !lastWasUnderscore {
        scalars.append("_")
        lastWasUnderscore = true
      }
    }
    let cleaned = String(scalars)
      .trimmingCharacters(in: CharacterSet(charactersIn: "._-"))
      .lowercased()
    let hasAlphaNum = cleaned.unicodeScalars.contains {
      CharacterSet.alphanumerics.contains($0)
    }
    if cleaned.isEmpty || !hasAlphaNum {
      return "clip"
    }
    return String(cleaned.prefix(48))
  }
}
