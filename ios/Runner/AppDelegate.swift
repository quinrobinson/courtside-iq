import Flutter
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = self.registrar(forPlugin: "OnDeviceAiChannel") {
      OnDeviceAiChannel.register(with: registrar)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

// MARK: - On-device AI (local-first plan, LF4)
//
// One channel, two calls:
//   status   -> {"available": Bool, "reason": String}
//   generate -> {"system": String, "prompt": String, "shape": "game" | "player"}
//               returns the model's answer as a JSON string in the same shape
//               the Edge Functions ask Claude for.
//
// Apple's model is driven with guided generation (@Generable), so the answer
// is always well-formed. Optional enums use the sentinel "none", which the Dart
// side reads as null (lib/courtside_iq/insight_prompts.dart).
//
// Needs Xcode 26 to build the FoundationModels part. Older Xcode compiles the
// stub, and the channel reports "sdk_too_old".

final class OnDeviceAiChannel {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "courtside_iq/ondevice_ai", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "status":
        result(OnDeviceAiChannel.status())
      case "generate":
        guard let args = call.arguments as? [String: Any],
              let system = args["system"] as? String,
              let prompt = args["prompt"] as? String,
              let shape = args["shape"] as? String else {
          result(FlutterError(code: "bad_args", message: "system, prompt and shape are required", details: nil))
          return
        }
        OnDeviceAiChannel.generate(system: system, prompt: prompt, shape: shape, result: result)
      case "memoryBytes":
        // Fuller insights: is this phone big enough to be offered the download.
        result(NSNumber(value: ProcessInfo.processInfo.physicalMemory))
      case "excludeFromBackup":
        // Fuller insights: the 3 GB model can be downloaded again, so it must
        // stay out of iCloud and computer backups.
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else {
          result(FlutterError(code: "bad_args", message: "path is required", details: nil))
          return
        }
        do {
          var url = URL(fileURLWithPath: path, isDirectory: true)
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try url.setResourceValues(values)
          result(true)
        } catch {
          result(FlutterError(code: "exclude_failed", message: error.localizedDescription, details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  static func status() -> [String: Any] {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      switch SystemLanguageModel.default.availability {
      case .available:
        return ["available": true, "reason": "available"]
      case .unavailable(let reason):
        return ["available": false, "reason": String(describing: reason)]
      @unknown default:
        return ["available": false, "reason": "unknown"]
      }
    }
    return ["available": false, "reason": "ios_too_old"]
    #else
    return ["available": false, "reason": "sdk_too_old"]
    #endif
  }

  static func generate(system: String, prompt: String, shape: String, result: @escaping FlutterResult) {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      Task {
        do {
          let session = LanguageModelSession(instructions: system)
          let object: [String: Any]
          switch shape {
          case "game":
            object = try await session.respond(to: prompt, generating: GameInsightOut.self).content.asDictionary
          case "player":
            object = try await session.respond(to: prompt, generating: PlayerInsightOut.self).content.asDictionary
          case "gameOd":
            object = try await session.respond(to: prompt, generating: GameInsightOdOut.self).content.asDictionary
          case "playerOd":
            object = try await session.respond(to: prompt, generating: PlayerInsightOdOut.self).content.asDictionary
          default:
            await MainActor.run {
              result(FlutterError(code: "bad_args", message: "unknown shape \(shape)", details: nil))
            }
            return
          }
          let data = try JSONSerialization.data(withJSONObject: object)
          let json = String(data: data, encoding: .utf8) ?? "{}"
          await MainActor.run { result(json) }
        } catch {
          await MainActor.run {
            result(FlutterError(code: "generation_failed", message: String(describing: error), details: nil))
          }
        }
      }
      return
    }
    #endif
    result(FlutterError(code: "unavailable", message: "Foundation Models needs iOS 26 and Xcode 26", details: nil))
  }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct GameInsightOut {
  @Guide(description: "The insight for the parent, 2 to 3 sentences")
  var text: String

  @Guide(description: "One-line headline, at most 50 characters, no player name, no pronoun at the start")
  var summary: String

  @Guide(description: "The metric this game is best described by, or none when no tier was given", .anyOf(["ppsa", "ast_tov", "disrupt", "effort", "none"]))
  var highlight_metric: String

  @Guide(description: "The tier of that metric, or none", .anyOf(["Solid", "Good", "Elite", "none"]))
  var tier_context: String

  var asDictionary: [String: Any] {
    ["text": text, "summary": summary, "highlight_metric": highlight_metric, "tier_context": tier_context]
  }
}

@available(iOS 26.0, *)
@Generable
struct PlayerInsightOut {
  @Guide(description: "2 to 6 word title")
  var headline: String

  @Guide(description: "1 to 2 sentences on the clearest strength, anchored to a trend. Max 40 words.")
  var whats_working: String

  @Guide(description: "1 to 2 sentences on one real growth area, framed positively. Max 40 words.")
  var needs_development: String

  @Guide(.anyOf(["improving", "stable", "declining"]))
  var trend_direction: String

  @Guide(.anyOf(["scoring", "playmaking", "disruption", "consistency"]))
  var strength_focus: String

  @Guide(description: "One concrete in-game moment and the read to watch for. Max 22 words.")
  var growth_edge: String

  var asDictionary: [String: Any] {
    [
      "headline": headline, "whats_working": whats_working,
      "needs_development": needs_development, "trend_direction": trend_direction,
      "strength_focus": strength_focus, "growth_edge": growth_edge,
    ]
  }
}

// v4-od shapes: the model writes only the sentences; the app owns every label.
@available(iOS 26.0, *)
@Generable
struct GameInsightOdOut {
  @Guide(description: "2 to 3 sentences for the parent, using the player's first name and no pronouns")
  var text: String

  // No summary: from v8-od the app writes it from the game's highlight (v7-od
  // led a 13-point game with "1 rebound and effort").
  var asDictionary: [String: Any] { ["text": text] }
}

@available(iOS 26.0, *)
@Generable
struct PlayerInsightOdOut {
  // No headline: from v7-od the app writes it (the model kept to this schema's
  // old "2 to 5 words" guide over the prompt's 3 to 6).
  @Guide(description: "1 to 2 sentences, at most 35 words, on the main strength")
  var whats_working: String

  @Guide(description: "1 to 2 sentences, at most 35 words, on the area to grow, framed as the next layer")
  var needs_development: String

  @Guide(description: "One sentence, at most 18 words, naming an in-game moment to watch for")
  var growth_edge: String

  var asDictionary: [String: Any] {
    [
      "whats_working": whats_working,
      "needs_development": needs_development, "growth_edge": growth_edge,
    ]
  }
}
#endif
