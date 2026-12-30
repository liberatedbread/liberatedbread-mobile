import ExternalAccessory
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Held for the app's lifetime: the registrar keeps its scene delegate
  /// weakly on some Flutter versions, and the channel must outlive launch.
  private var shareIn: ShareInHandler?
  private var externalAccessory: ExternalAccessoryHandler?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ShareInHandler") {
      let handler = ShareInHandler(messenger: registrar.messenger())
      registrar.addSceneDelegate(handler)
      shareIn = handler
    }
    // Only when Info.plist declares an accessory protocol. It declares none
    // until Brother issues a PPID (see the comment there), and with none iOS
    // would open no session: the handler is then not started, so nothing in
    // the running app touches EAAccessoryManager. Dart does not call the
    // channel either (ClassicSppService.ios).
    if !ExternalAccessoryHandler.declaredProtocols.isEmpty,
      let registrar = engineBridge.pluginRegistry.registrar(
        forPlugin: "ExternalAccessoryHandler")
    {
      externalAccessory = ExternalAccessoryHandler(messenger: registrar.messenger())
    }
  }
}

/// Photos and PDFs opened in this app from another one — Files' "Open in",
/// "Copy to Liberated Bread" — handed to Dart to print, over the same
/// share_in channel Android's share intent uses.
///
/// The document types in Info.plist are what put the app in those menus;
/// with LSSupportsOpeningDocumentsInPlace off, iOS copies the file into the
/// app's Inbox first, so it is readable without a security scope (one is
/// still honoured if present).
final class ShareInHandler: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  private static let maxBytes = 32 * 1024 * 1024

  private let channel: FlutterMethodChannel
  /// A file the app was launched with, held until Dart asks for it.
  private var pending: [String: Any]?

  static func register(with registrar: FlutterPluginRegistrar) {}

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "ca.pigscanfly.liberatedbread/share_in", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "initialShare":
        result(self?.pending)
        self?.pending = nil
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// A cold launch with a file: hold it for Dart's first ask. The selector is
  /// spelled out because an optional ObjC requirement whose Swift name drifts
  /// is not an error — it is silently never called.
  @objc(scene:willConnectToSession:options:)
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let url = connectionOptions?.urlContexts.first?.url, let share = read(url) else {
      return false
    }
    pending = share
    return true
  }

  /// A file opened while the app runs: straight to Dart.
  @objc(scene:openURLContexts:)
  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    guard let url = URLContexts.first?.url, let share = read(url) else { return false }
    channel.invokeMethod("shared", arguments: share)
    return true
  }

  /// What Dart is told about [url]: the file, or why there is none.
  ///
  /// nil only for a URL that is not a file at all — not a share. A file
  /// that is too big or cannot be read comes back as an error payload
  /// (`error`: "too_large" or "unreadable", plus `name`), which Dart turns
  /// into a message. Returning nil for those opened the app on a blank
  /// screen: the user picked "Open in Liberated Bread" and nothing happened.
  private func read(_ url: URL) -> [String: Any]? {
    guard url.isFileURL else { return nil }
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
      if scoped { url.stopAccessingSecurityScopedResource() }
      removeInboxCopy(url)
    }
    // The size first: a large video "opened in" would otherwise be read
    // whole into memory only to be refused.
    if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      size > ShareInHandler.maxBytes
    {
      return failure("too_large", url)
    }
    guard let data = try? Data(contentsOf: url), !data.isEmpty else {
      return failure("unreadable", url)
    }
    guard data.count <= ShareInHandler.maxBytes else {
      return failure("too_large", url)
    }
    let ext = url.pathExtension.lowercased()
    let mime = ext == "pdf" ? "application/pdf" : "image/\(ext.isEmpty ? "*" : ext)"
    return [
      "bytes": FlutterStandardTypedData(bytes: data),
      "mime": mime,
      "name": url.lastPathComponent,
    ]
  }

  /// The payload for a file that could not be handed over. No `bytes` key:
  /// that absence, with `error` present, is how Dart tells it from a file.
  private func failure(_ reason: String, _ url: URL) -> [String: Any] {
    return ["error": reason, "name": url.lastPathComponent]
  }

  /// iOS copies a file "opened in" this app into Documents/Inbox, and never
  /// removes it: the bytes are in memory by now, so the copy goes. Only that
  /// copy — a file opened in place elsewhere is the user's, not ours.
  private func removeInboxCopy(_ url: URL) {
    guard
      let documents = FileManager.default.urls(
        for: .documentDirectory, in: .userDomainMask
      ).first
    else { return }
    let inbox = documents.appendingPathComponent("Inbox", isDirectory: true)
      .standardizedFileURL.resolvingSymlinksInPath().path
    let file = url.standardizedFileURL.resolvingSymlinksInPath().path
    guard file.hasPrefix(inbox + "/") else { return }
    try? FileManager.default.removeItem(atPath: file)
  }
}

/// Bluetooth Classic on an iPhone, the only way iOS allows it: as a byte
/// pipe to an Apple-certified (MFi) accessory through ExternalAccessory.
///
/// CoreBluetooth is Low Energy only and iOS has no RFCOMM socket. What it
/// has is EASession: a pair of streams to an accessory that speaks iAP2 and
/// names a protocol string this app also lists under
/// UISupportedExternalAccessoryProtocols in Info.plist. A device that is not
/// MFi, or whose protocol string is not listed there, is invisible here and
/// to every other app; no amount of code changes that.
///
/// This class is the pipe and nothing else. Which bytes make a printer's
/// status request, how replies are framed and when a job has finished are
/// all decided in Dart (ExternalAccessorySppService), where they are shared
/// with the Linux RFCOMM path and unit-tested. One session at a time: the
/// accessories this drives take one connection.
///
/// Channel `ca.pigscanfly.liberatedbread/external_accessory`:
///   accessories            -> [{id, name, manufacturer, model, serial, protocols}]
///   showPicker             -> nil, or FlutterError(picker_cancelled | picker_not_found | picker_failed)
///   open {id, protocol}    -> nil, or FlutterError(not_connected | open_failed)
///   write {bytes}          -> nil, or FlutterError(not_open)
///   close                  -> nil
/// and, to Dart: `data` (bytes read), `closed` (the session ended).
final class ExternalAccessoryHandler: NSObject, FlutterPlugin, StreamDelegate {
  private let channel: FlutterMethodChannel
  private var session: EASession?
  /// Bytes accepted from Dart that the output stream has not taken yet.
  private var outbox = Data()

  static func register(with registrar: FlutterPluginRegistrar) {}

  /// The protocol strings Info.plist declares. iOS reports an accessory's
  /// full list, but opens a session only for one that is declared. Read by
  /// AppDelegate too, which does not start the handler when there are none.
  fileprivate static var declaredProtocols: [String] {
    return Bundle.main.object(forInfoDictionaryKey: "UISupportedExternalAccessoryProtocols")
      as? [String] ?? []
  }

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "ca.pigscanfly.liberatedbread/external_accessory", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handle(call, result: result)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(accessoryDidDisconnect(_:)),
      name: .EAAccessoryDidDisconnect, object: nil)
    EAAccessoryManager.shared().registerForLocalNotifications()
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    switch call.method {
    case "accessories":
      result(usableAccessories().map(describe))
    case "showPicker":
      showPicker(result)
    case "open":
      guard let id = arguments?["id"] as? Int,
        let proto = arguments?["protocol"] as? String
      else {
        result(FlutterError(code: "bad_arguments", message: "open needs id and protocol", details: nil))
        return
      }
      open(connectionID: id, proto: proto, result: result)
    case "write":
      guard let bytes = arguments?["bytes"] as? FlutterStandardTypedData else {
        result(FlutterError(code: "bad_arguments", message: "write needs bytes", details: nil))
        return
      }
      guard session != nil else {
        result(FlutterError(code: "not_open", message: "no accessory session is open", details: nil))
        return
      }
      outbox.append(bytes.data)
      drain()
      result(nil)
    case "close":
      closeSession(notify: false)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Connected accessories this app may open: those that speak at least one
  /// protocol Info.plist declares.
  private func usableAccessories() -> [EAAccessory] {
    let declared = Set(ExternalAccessoryHandler.declaredProtocols)
    return EAAccessoryManager.shared().connectedAccessories.filter { accessory in
      accessory.protocolStrings.contains { declared.contains($0) }
    }
  }

  private func describe(_ accessory: EAAccessory) -> [String: Any] {
    let declared = Set(ExternalAccessoryHandler.declaredProtocols)
    return [
      "id": accessory.connectionID,
      "name": accessory.name,
      "manufacturer": accessory.manufacturer,
      "model": accessory.modelNumber,
      "serial": accessory.serialNumber,
      "protocols": accessory.protocolStrings.filter { declared.contains($0) },
    ]
  }

  /// The system's own sheet of nearby MFi Bluetooth accessories. Choosing
  /// one pairs and connects it; it then appears in `accessories`.
  private func showPicker(_ result: @escaping FlutterResult) {
    EAAccessoryManager.shared().showBluetoothAccessoryPicker(withNameFilter: nil) { error in
      DispatchQueue.main.async {
        guard let error = error as NSError? else {
          result(nil)
          return
        }
        // EABluetoothAccessoryPickerError: 0 already connected, 1 not found,
        // 2 cancelled, 3 failed. Already connected is the outcome wanted.
        switch error.code {
        case 0:
          result(nil)
        case 1:
          result(FlutterError(code: "picker_not_found", message: error.localizedDescription, details: nil))
        case 2:
          result(FlutterError(code: "picker_cancelled", message: error.localizedDescription, details: nil))
        default:
          result(FlutterError(code: "picker_failed", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func open(connectionID: Int, proto: String, result: FlutterResult) {
    closeSession(notify: false)
    guard
      let accessory = usableAccessories().first(where: { $0.connectionID == connectionID }),
      accessory.protocolStrings.contains(proto)
    else {
      result(FlutterError(code: "not_connected", message: "the accessory is not connected", details: nil))
      return
    }
    guard let opened = EASession(accessory: accessory, forProtocol: proto),
      let input = opened.inputStream, let output = opened.outputStream
    else {
      result(FlutterError(code: "open_failed", message: "iOS would not open a session to the accessory", details: nil))
      return
    }
    session = opened
    outbox.removeAll()
    for stream in [input, output] as [Stream] {
      stream.delegate = self
      stream.schedule(in: .main, forMode: .default)
      stream.open()
    }
    result(nil)
  }

  /// Hand the output stream as much of the outbox as it will take now; the
  /// rest goes when it reports space again.
  private func drain() {
    guard let output = session?.outputStream else { return }
    while !outbox.isEmpty && output.hasSpaceAvailable {
      let count = outbox.count
      let written = outbox.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int in
        guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return output.write(base, maxLength: count)
      }
      if written <= 0 { break }
      outbox.removeFirst(written)
    }
  }

  func stream(_ aStream: Stream, handle eventCode: Stream.Event) {
    switch eventCode {
    case .hasBytesAvailable:
      guard let input = aStream as? InputStream else { return }
      var buffer = [UInt8](repeating: 0, count: 4096)
      while input.hasBytesAvailable {
        let read = input.read(&buffer, maxLength: buffer.count)
        if read <= 0 { break }
        channel.invokeMethod(
          "data", arguments: FlutterStandardTypedData(bytes: Data(buffer[0..<read])))
      }
    case .hasSpaceAvailable:
      drain()
    case .endEncountered, .errorOccurred:
      closeSession(notify: true)
    default:
      break
    }
  }

  @objc private func accessoryDidDisconnect(_ note: Notification) {
    guard let gone = note.userInfo?[EAAccessoryKey] as? EAAccessory,
      let current = session?.accessory, gone.connectionID == current.connectionID
    else { return }
    closeSession(notify: true)
  }

  private func closeSession(notify: Bool) {
    guard let closing = session else { return }
    session = nil
    outbox.removeAll()
    for stream in [closing.inputStream, closing.outputStream] as [Stream?] {
      stream?.close()
      stream?.remove(from: .main, forMode: .default)
      stream?.delegate = nil
    }
    if notify { channel.invokeMethod("closed", arguments: nil) }
  }
}
