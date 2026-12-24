import Flutter
import Foundation
import ImageIO
import Vision

/// Reads the words in a picture with Apple's Vision. The picture never leaves
/// the phone.
///
///   status  -> { available, ready }   always ready: Vision is part of iOS
///   prepare -> { ready }
///   read    { path } -> [ { text, left, top, height } ]   shares of the size
enum ReadTextChannel {
  static let name = "azaman/read_text"

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "status":
        result(["available": true, "ready": true])
      case "prepare":
        result(["ready": true])
      case "read":
        guard let arguments = call.arguments as? [String: Any],
          let path = arguments["path"] as? String
        else {
          result(failed)
          return
        }
        read(path: path, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static var failed: FlutterError {
    FlutterError(code: "read_text_failed", message: nil, details: nil)
  }

  private static func read(path: String, result: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      // Names and transaction IDs are not dictionary words.
      request.usesLanguageCorrection = false
      request.recognitionLanguages = ["en-US"]

      let url = URL(fileURLWithPath: path)
      let handler = VNImageRequestHandler(
        url: url, orientation: orientation(of: url), options: [:])
      do {
        try handler.perform([request])
      } catch {
        DispatchQueue.main.async { result(failed) }
        return
      }

      let lines: [[String: Any]] = (request.results ?? []).compactMap { found in
        guard let best = found.topCandidates(1).first else { return nil }
        // Vision counts from the bottom left; the app counts from the top.
        let box = found.boundingBox
        return [
          "text": best.string,
          "left": Double(box.minX),
          "top": Double(1 - box.maxY),
          "height": Double(box.height),
        ]
      }
      DispatchQueue.main.async { result(lines) }
    }
  }

  private static func orientation(of url: URL) -> CGImagePropertyOrientation {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let raw = properties[kCGImagePropertyOrientation] as? UInt32,
      let orientation = CGImagePropertyOrientation(rawValue: raw)
    else { return .up }
    return orientation
  }
}
