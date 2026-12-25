import Foundation

enum Persistence {
    private static let defaults = UserDefaults.standard
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    static func loadSettings() -> AppSettings {
        load("gpsnav.settings", as: AppSettings.self) ?? AppSettings()
    }

    static func saveSettings(_ settings: AppSettings) {
        save(settings, key: "gpsnav.settings")
    }

    static func loadFavorites() -> [SavedPlace] {
        load("gpsnav.favorites", as: [SavedPlace].self) ?? []
    }

    static func saveFavorites(_ places: [SavedPlace]) {
        save(places, key: "gpsnav.favorites")
    }

    static func loadRecents() -> [SavedPlace] {
        load("gpsnav.recents", as: [SavedPlace].self) ?? []
    }

    static func saveRecents(_ places: [SavedPlace]) {
        save(places, key: "gpsnav.recents")
    }

    static func loadReports() -> [RoadReport] {
        (load("gpsnav.reports", as: [RoadReport].self) ?? []).filter { !$0.isExpired }
    }

    static func saveReports(_ reports: [RoadReport]) {
        save(reports.filter { !$0.isExpired }, key: "gpsnav.reports")
    }

    static func loadCameraCache() -> CameraCache? {
        load("gpsnav.cameras.cache", as: CameraCache.self)
    }

    static func saveCameraCache(_ cache: CameraCache) {
        save(cache, key: "gpsnav.cameras.cache")
    }

    private static func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private static func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? encoder.encode(value) {
            defaults.set(data, forKey: key)
        }
    }
}

struct CameraCache: Codable {
    var fetchedAt: Date
    var south: Double
    var west: Double
    var north: Double
    var east: Double
    var cameras: [SpeedCamera]
}
