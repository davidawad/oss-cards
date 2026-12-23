import AVFoundation

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Short sounds, a few copies of each so they can overlap.
public class TableSoundPlugin: NSObject, FlutterPlugin {
  private var players: [String: [AVAudioPlayer]] = [:]
  private var next: [String: Int] = [:]

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
      // Quiet when the phone is, and never stops someone's music.
      try? AVAudioSession.sharedInstance().setCategory(.ambient)
    #else
      let messenger = registrar.messenger
    #endif
    registrar.addMethodCallDelegate(
      TableSoundPlugin(),
      channel: FlutterMethodChannel(name: "cardroom/sound", binaryMessenger: messenger))
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any], let id = args["id"] as? String else {
      return result(FlutterMethodNotImplemented)
    }
    switch call.method {
    case "load":
      guard let wav = args["wav"] as? FlutterStandardTypedData else {
        return result(FlutterError(code: "load", message: "no sound data", details: nil))
      }
      do {
        players[id] = try (0..<3).map { _ in
          let p = try AVAudioPlayer(data: wav.data)
          p.prepareToPlay()
          return p
        }
        result(nil)
      } catch {
        result(FlutterError(code: "load", message: error.localizedDescription, details: nil))
      }
    case "play":
      if let copies = players[id], !copies.isEmpty {
        let i = next[id, default: 0] % copies.count
        next[id] = i + 1
        copies[i].volume = Float(args["volume"] as? Double ?? 1)
        copies[i].currentTime = 0
        copies[i].play()
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
