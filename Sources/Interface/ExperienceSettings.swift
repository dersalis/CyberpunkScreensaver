import Foundation
import ScreenSaver
import notify
import Observation

enum RenderBudget: String, Codable, CaseIterable, Identifiable {
    case adaptive, efficient, cinematic
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct ExperienceSettings: Codable, Equatable {
    private static let defaultRainfall = 0.95
    private static let defaultCondensation = 0.35
    private static let defaultLuminosity = 0.90

    var realm: Realm = .neonStreets
    var rainfall = Self.defaultRainfall
    var veil = Self.defaultCondensation
    var luminosity = Self.defaultLuminosity
    var chronograph = false
    var cameraDrift = true
    var independentDisplays = false
    var budget: RenderBudget = .adaptive

    func normalized() -> Self {
        var copy = self
        func clamp(_ value: Double, _ fallback: Double) -> Double {
            value.isFinite ? min(max(value, 0), 1) : fallback
        }
        copy.rainfall = clamp(rainfall, realm == .neonStreets ? Self.defaultRainfall : 0.60)
        copy.veil = clamp(veil, realm == .neonStreets ? Self.defaultCondensation : 0.55)
        copy.luminosity = clamp(luminosity, realm == .neonStreets ? Self.defaultLuminosity : 0.70)
        return copy
    }
}

enum ExperienceStore {
    static let event = "local.ashesandtechnology.experience.changed"
    static let key = "Experience.v1"
    private static var defaults: ScreenSaverDefaults? {
        ScreenSaverDefaults(forModuleWithName: "local.ashesandtechnology.screensaver")
    }

    static func load() -> ExperienceSettings {
        guard let defaults else { return .init() }
        _ = defaults.synchronize()
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(ExperienceSettings.self, from: data)
        else { return .init() }
        return value.normalized()
    }

    static func save(_ value: ExperienceSettings) {
        guard let defaults, let data = try? JSONEncoder().encode(value.normalized()) else { return }
        defaults.set(data, forKey: key)
        _ = defaults.synchronize()
        notify_post(event)
    }
}

@Observable
final class ControlDeckModel {
    var draft: ExperienceSettings
    init(settings: ExperienceSettings = ExperienceStore.load()) { draft = settings }
    func reset() { draft = .init() }
}
