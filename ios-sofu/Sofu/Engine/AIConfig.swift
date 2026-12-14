import Foundation

/// Which AI models the app uses. Change the ids here to switch models;
/// nothing else in the app needs to change.
nonisolated enum AIConfig {
    /// Garment recognition (photo → name, slot, colour…).
    static let visionModel = "google/gemini-3.8-flash"
    /// Tried automatically when the main model is unavailable.
    static let visionFallbacks = ["google/gemini-3.5-flash-lite"]
    /// Fast reads (garment photos, intents) where 3–5 seconds matters more than depth.
    static let fastModel = "google/gemini-3.5-flash-lite"
    static let fastFallbacks = ["google/gemini-3.1-flash-lite"]
    /// Try-on images: the person's own face and body wearing the outfit.
    static let imageModel = "google/gemini-3.1-flash-image"
    static let imageFallbacks = ["google/gemini-2.5-flash-image"]

    /// Shown to the user before any photo leaves the phone.
    static let providerName = "Google（Gemini）"
    static let providerPrivacyURL = URL(string: "https://policies.google.com/privacy")!

    static var toolkitURL: String {
        let value = Config.EXPO_PUBLIC_TOOLKIT_URL
        return value.isEmpty ? "https://toolkit.rork.com" : value
    }

    static var secretKey: String { Config.EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY }
}
