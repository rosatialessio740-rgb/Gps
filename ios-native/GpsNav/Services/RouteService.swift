import CoreLocation
import Foundation
import MapKit

enum RouteService {
    static func calculate(
        from origin: CLLocationCoordinate2D,
        to destination: MKMapItem,
        avoidTolls: Bool,
        avoidHighways: Bool
    ) async throws -> [MKRoute] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = destination
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        request.tollPreference = avoidTolls ? .avoid : .any
        request.highwayPreference = avoidHighways ? .avoid : .any
        request.departureDate = Date()

        let response = try await MKDirections(request: request).calculate()
        let routes = Array(response.routes.prefix(3))
        if routes.isEmpty {
            throw RouteError.noRoute
        }
        return routes
    }
}

enum RouteError: LocalizedError {
    case noRoute
    case missingOrigin

    var errorDescription: String? {
        switch self {
        case .noRoute: return "Nessun percorso disponibile per questa destinazione."
        case .missingOrigin: return "Posizione attuale non disponibile. Attendi il GPS."
        }
    }
}
