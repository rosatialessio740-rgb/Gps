import CoreLocation
import Foundation
import MapKit
import SwiftUI
import UIKit

enum AppPhase: Equatable {
    case browsing
    case routePreview
    case navigating
}

enum FollowMode: String, CaseIterable, Identifiable {
    case free
    case follow
    case heading

    var id: String { rawValue }

    var next: FollowMode {
        switch self {
        case .free: return .follow
        case .follow: return .heading
        case .heading: return .free
        }
    }

    var symbolName: String {
        switch self {
        case .free: return "location"
        case .follow: return "location.fill"
        case .heading: return "location.north.line.fill"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .free: return "Segui posizione"
        case .follow: return "Segui con direzione"
        case .heading: return "Mappa libera"
        }
    }
}

enum MapStyleOption: String, Codable, CaseIterable, Identifiable {
    case standard
    case satellite
    case hybrid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Standard"
        case .satellite: return "Satellite"
        case .hybrid: return "Ibrida"
        }
    }
}

enum AppearanceOverride: String, Codable, CaseIterable, Identifiable {
    case system
    case day
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Automatico"
        case .day: return "Giorno"
        case .night: return "Notte"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .day: return .light
        case .night: return .dark
        }
    }

    var userInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .day: return .light
        case .night: return .dark
        }
    }
}

enum AudioMode: String, Codable, CaseIterable, Identifiable {
    case voice
    case alertsOnly
    case muted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .voice: return "Voce attiva"
        case .alertsOnly: return "Solo avvisi"
        case .muted: return "Muto"
        }
    }

    var symbolName: String {
        switch self {
        case .voice: return "speaker.wave.2.fill"
        case .alertsOnly: return "bell.fill"
        case .muted: return "speaker.slash.fill"
        }
    }

    var next: AudioMode {
        switch self {
        case .voice: return .alertsOnly
        case .alertsOnly: return .muted
        case .muted: return .voice
        }
    }

    var allowsVoice: Bool { self == .voice }
    var allowsAlerts: Bool { self != .muted }
}

enum SpeedUnit: String, Codable, CaseIterable, Identifiable {
    case kmh
    case mph

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kmh: return "km/h"
        case .mph: return "mph"
        }
    }

    func displaySpeed(fromMetersPerSecond speed: CLLocationSpeed) -> Int {
        guard speed >= 0 else { return 0 }
        switch self {
        case .kmh: return Int((speed * 3.6).rounded())
        case .mph: return Int((speed * 2.236936).rounded())
        }
    }

    func displayLimit(_ kmh: Int) -> Int {
        switch self {
        case .kmh: return kmh
        case .mph: return Int((Double(kmh) / 1.60934).rounded())
        }
    }
}

enum FavoriteKind: String, Codable {
    case home
    case work
    case custom
}

struct SavedPlace: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
    var kind: FavoriteKind
    var savedAt: Date

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(
        id: UUID = UUID(),
        name: String,
        subtitle: String,
        coordinate: CLLocationCoordinate2D,
        kind: FavoriteKind,
        savedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.kind = kind
        self.savedAt = savedAt
    }
}

struct PlaceSelection: Identifiable, Equatable {
    var id: String
    var name: String
    var subtitle: String
    var coordinate: CLLocationCoordinate2D
    var mapItem: MKMapItem?

    static func == (lhs: PlaceSelection, rhs: PlaceSelection) -> Bool {
        lhs.id == rhs.id
    }

    init(mapItem: MKMapItem) {
        let coordinate = mapItem.placemark.coordinate
        self.mapItem = mapItem
        self.name = mapItem.name ?? mapItem.placemark.title ?? "Luogo selezionato"
        self.subtitle = mapItem.placemark.title ?? Formatters.coordinate(coordinate)
        self.coordinate = coordinate
        self.id = "\(coordinate.latitude),\(coordinate.longitude),\(name)"
    }

    init(name: String, subtitle: String, coordinate: CLLocationCoordinate2D) {
        self.mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        self.mapItem?.name = name
        self.name = name
        self.subtitle = subtitle
        self.coordinate = coordinate
        self.id = "\(coordinate.latitude),\(coordinate.longitude),\(name)"
    }

    init(saved: SavedPlace) {
        self.init(name: saved.name, subtitle: saved.subtitle, coordinate: saved.coordinate)
    }
}

struct SearchSuggestion: Identifiable, Equatable {
    var id: String
    var title: String
    var subtitle: String
    var symbolName: String
    var completion: MKLocalSearchCompletion?

    static func == (lhs: SearchSuggestion, rhs: SearchSuggestion) -> Bool {
        lhs.id == rhs.id
    }
}

struct RouteChoice: Identifiable {
    var id: Int
    var route: MKRoute
    var isPrimary: Bool
    var label: String
    var deltaText: String?

    var distanceText: String { Formatters.distance(route.distance) }
    var durationText: String { Formatters.duration(route.expectedTravelTime) }
    var etaText: String { Formatters.eta(after: route.expectedTravelTime) }
    var title: String { label }
}

struct ManeuverState: Equatable {
    var instruction: String
    var streetName: String
    var distanceMeters: CLLocationDistance
    var symbolName: String
    var nextInstruction: String?
}

struct TripSummary: Equatable {
    var destinationName: String
    var distanceMeters: CLLocationDistance
    var duration: TimeInterval
    var maxSpeedMps: CLLocationSpeed
    var averageSpeedMps: CLLocationSpeed
    var arrived: Bool
}

struct SpeedCamera: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var latitude: Double
    var longitude: Double
    var maxspeedKmh: Int?
    var source: String

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum ReportKind: String, Codable, CaseIterable, Identifiable {
    case fixedCamera
    case mobileCamera
    case police
    case checkpoint
    case trafficModerate
    case trafficHeavy
    case trafficStopped
    case accident
    case roadworks
    case obstacle
    case pothole
    case stalledVehicle
    case weather
    case fog

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fixedCamera: return "Autovelox fisso"
        case .mobileCamera: return "Autovelox mobile"
        case .police: return "Polizia"
        case .checkpoint: return "Posto di blocco"
        case .trafficModerate: return "Traffico moderato"
        case .trafficHeavy: return "Traffico intenso"
        case .trafficStopped: return "Traffico bloccato"
        case .accident: return "Incidente"
        case .roadworks: return "Lavori in corso"
        case .obstacle: return "Ostacolo"
        case .pothole: return "Buca"
        case .stalledVehicle: return "Veicolo fermo"
        case .weather: return "Maltempo"
        case .fog: return "Nebbia"
        }
    }

    var symbolName: String {
        switch self {
        case .fixedCamera, .mobileCamera: return "camera.fill"
        case .police: return "shield.fill"
        case .checkpoint: return "hand.raised.fill"
        case .trafficModerate, .trafficHeavy, .trafficStopped: return "car.2.fill"
        case .accident: return "exclamationmark.triangle.fill"
        case .roadworks: return "hammer.fill"
        case .obstacle: return "cone.fill"
        case .pothole: return "circle.dashed"
        case .stalledVehicle: return "car.fill"
        case .weather: return "cloud.rain.fill"
        case .fog: return "cloud.fog.fill"
        }
    }

    var tint: Color {
        switch self {
        case .fixedCamera, .mobileCamera: return .orange
        case .police, .checkpoint: return .blue
        case .trafficModerate: return .yellow
        case .trafficHeavy, .trafficStopped, .accident: return .red
        case .roadworks, .obstacle, .pothole, .stalledVehicle: return .orange
        case .weather, .fog: return .cyan
        }
    }

    var persists: Bool {
        self == .fixedCamera
    }

    var ttl: TimeInterval {
        switch self {
        case .fixedCamera: return 60 * 60 * 24 * 90
        case .mobileCamera, .police, .checkpoint: return 60 * 60 * 3
        case .trafficModerate, .trafficHeavy, .trafficStopped: return 60 * 60 * 2
        case .accident: return 60 * 60 * 3
        case .roadworks: return 60 * 60 * 12
        case .obstacle, .pothole, .stalledVehicle: return 60 * 60 * 4
        case .weather, .fog: return 60 * 60 * 3
        }
    }

    var spokenAlert: String {
        switch self {
        case .fixedCamera: return "Attenzione, autovelox fisso"
        case .mobileCamera: return "Attenzione, autovelox mobile"
        case .police: return "Attenzione, polizia segnalata"
        case .checkpoint: return "Attenzione, posto di blocco"
        case .trafficModerate: return "Attenzione, traffico moderato"
        case .trafficHeavy: return "Attenzione, traffico intenso"
        case .trafficStopped: return "Attenzione, traffico bloccato"
        case .accident: return "Attenzione, incidente"
        case .roadworks: return "Attenzione, lavori in corso"
        case .obstacle: return "Attenzione, ostacolo sulla strada"
        case .pothole: return "Attenzione, buca sulla strada"
        case .stalledVehicle: return "Attenzione, veicolo fermo"
        case .weather: return "Attenzione, maltempo"
        case .fog: return "Attenzione, nebbia"
        }
    }

    var voiceClipId: String {
        VoiceClipMapper.alertClip(for: self)
    }
}

struct RoadReport: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var kind: ReportKind
    var latitude: Double
    var longitude: Double
    var createdAt: Date
    var confirmations: Int
    var maxspeedKmh: Int?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var isExpired: Bool {
        Date().timeIntervalSince(createdAt) > kind.ttl
    }
}

struct ProximityAlert: Identifiable, Equatable {
    var id: String
    var title: String
    var subtitle: String
    var distanceMeters: CLLocationDistance
    var speedLimitKmh: Int?
    var symbolName: String
    var tintName: String
}

struct AppSettings: Codable, Equatable {
    var speedUnit: SpeedUnit = .kmh
    var voiceGuidanceEnabled: Bool = true
    var audioMode: AudioMode = .voice
    var alertDistanceMeters: Int = 500
    var avoidTolls: Bool = false
    var avoidHighways: Bool = false
    var mapStyle: MapStyleOption = .standard
    var appearance: AppearanceOverride = .system
    var loadOSMCameras: Bool = true
    var simulationMode: Bool = false
    var voiceIdentifier: String? = nil
    var voiceStyle: VoiceStyle = .relaxing
    var voicePackId: String = "isabella"
    var useSystemVoice: Bool = false
    var customVoicePacks: [CustomVoicePack] = []

    static let alertDistanceOptions = [300, 500, 800, 1000]

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        speedUnit = try container.decodeIfPresent(SpeedUnit.self, forKey: .speedUnit) ?? .kmh
        voiceGuidanceEnabled = try container.decodeIfPresent(Bool.self, forKey: .voiceGuidanceEnabled) ?? true
        audioMode = try container.decodeIfPresent(AudioMode.self, forKey: .audioMode) ?? .voice
        alertDistanceMeters = try container.decodeIfPresent(Int.self, forKey: .alertDistanceMeters) ?? 500
        avoidTolls = try container.decodeIfPresent(Bool.self, forKey: .avoidTolls) ?? false
        avoidHighways = try container.decodeIfPresent(Bool.self, forKey: .avoidHighways) ?? false
        mapStyle = try container.decodeIfPresent(MapStyleOption.self, forKey: .mapStyle) ?? .standard
        appearance = try container.decodeIfPresent(AppearanceOverride.self, forKey: .appearance) ?? .system
        loadOSMCameras = try container.decodeIfPresent(Bool.self, forKey: .loadOSMCameras) ?? true
        simulationMode = try container.decodeIfPresent(Bool.self, forKey: .simulationMode) ?? false
        voiceIdentifier = try container.decodeIfPresent(String.self, forKey: .voiceIdentifier)
        voiceStyle = try container.decodeIfPresent(VoiceStyle.self, forKey: .voiceStyle) ?? .relaxing
        voicePackId = try container.decodeIfPresent(String.self, forKey: .voicePackId) ?? "isabella"
        useSystemVoice = try container.decodeIfPresent(Bool.self, forKey: .useSystemVoice) ?? false
        customVoicePacks = try container.decodeIfPresent([CustomVoicePack].self, forKey: .customVoicePacks) ?? []
    }
}

enum SearchCategory: String, CaseIterable, Identifiable {
    case fuel
    case parking
    case restaurants
    case coffee
    case pharmacy
    case supermarket
    case hospital
    case services
    case ev

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fuel: return "Benzinai"
        case .parking: return "Parcheggi"
        case .restaurants: return "Ristoranti"
        case .coffee: return "Bar"
        case .pharmacy: return "Farmacie"
        case .supermarket: return "Supermercati"
        case .hospital: return "Ospedali"
        case .services: return "Autovelox"
        case .ev: return "Ricarica EV"
        }
    }

    var query: String {
        switch self {
        case .fuel: return "distributore benzina"
        case .parking: return "parcheggio"
        case .restaurants: return "ristoranti"
        case .coffee: return "bar caffè"
        case .pharmacy: return "farmacia"
        case .supermarket: return "supermercato"
        case .hospital: return "ospedale"
        case .services: return "autovelox"
        case .ev: return "ricarica auto elettriche"
        }
    }

    var symbolName: String {
        switch self {
        case .fuel: return "fuelpump.fill"
        case .parking: return "parkingsign"
        case .restaurants: return "fork.knife"
        case .coffee: return "cup.and.saucer.fill"
        case .pharmacy: return "cross.case.fill"
        case .supermarket: return "cart.fill"
        case .hospital: return "cross.fill"
        case .services: return "camera.fill"
        case .ev: return "bolt.car.fill"
        }
    }

    var tint: Color {
        switch self {
        case .fuel: return .orange
        case .parking: return .blue
        case .restaurants: return .red
        case .coffee: return .brown
        case .pharmacy: return .green
        case .supermarket: return .mint
        case .hospital: return .pink
        case .services: return .orange
        case .ev: return .teal
        }
    }
}

final class SearchResultAnnotation: NSObject, MKAnnotation {
    let place: PlaceSelection
    var coordinate: CLLocationCoordinate2D { place.coordinate }
    var title: String? { place.name }
    var subtitle: String? { place.subtitle }

    init(place: PlaceSelection) {
        self.place = place
    }
}

final class RouteBadgeAnnotation: NSObject, MKAnnotation {
    let routeIndex: Int
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let subtitle: String?

    init(routeIndex: Int, coordinate: CLLocationCoordinate2D, title: String, subtitle: String?) {
        self.routeIndex = routeIndex
        self.coordinate = coordinate
        self.title = title
        self.subtitle = subtitle
    }
}

final class DestinationAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let subtitle: String?

    init(place: PlaceSelection) {
        coordinate = place.coordinate
        title = place.name
        subtitle = place.subtitle
    }
}

final class CameraAnnotation: NSObject, MKAnnotation {
    let camera: SpeedCamera
    var coordinate: CLLocationCoordinate2D { camera.coordinate }
    var title: String? { "Autovelox" }
    var subtitle: String? {
        if let limit = camera.maxspeedKmh {
            return "Limite \(limit) km/h"
        }
        return "Controllo velocità"
    }

    init(camera: SpeedCamera) {
        self.camera = camera
    }
}

final class ReportAnnotation: NSObject, MKAnnotation {
    let report: RoadReport
    var coordinate: CLLocationCoordinate2D { report.coordinate }
    var title: String? { report.kind.title }
    var subtitle: String? { "Tocca per confermare o rimuovere" }

    init(report: RoadReport) {
        self.report = report
    }
}

enum RouteStrokeKind {
    case remaining
    case remainingCasing
    case traveled
    case traveledCasing
    case alternative
    case alternativeCasing
}

final class RoutePolyline: MKPolyline {
    var isPrimary: Bool = true
    var routeIndex: Int = 0
    var kind: RouteStrokeKind = .remaining
}
