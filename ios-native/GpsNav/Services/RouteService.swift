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

    static func labeledChoices(from routes: [MKRoute]) -> [RouteChoice] {
        guard !routes.isEmpty else { return [] }
        let fastestTime = routes.map(\.expectedTravelTime).min() ?? 0
        let shortestDistance = routes.map(\.distance).min() ?? 0
        let fastestIndex = routes.firstIndex(where: { abs($0.expectedTravelTime - fastestTime) < 1 }) ?? 0
        let shortestIndex = routes.firstIndex(where: { abs($0.distance - shortestDistance) < 1 }) ?? 0

        return routes.enumerated().map { index, route in
            let label: String
            if index == fastestIndex {
                label = "Più veloce"
            } else if index == shortestIndex {
                label = "Più vicino"
            } else {
                label = "Alternativo"
            }
            let delta: String?
            if index == fastestIndex {
                delta = nil
            } else {
                delta = "\(Formatters.deltaDuration(route.expectedTravelTime - fastestTime)) · \(Formatters.deltaDistance(route.distance - shortestDistance))"
            }
            return RouteChoice(
                id: index,
                route: route,
                isPrimary: index == fastestIndex,
                label: label,
                deltaText: delta
            )
        }
        .sorted { lhs, rhs in
            if lhs.isPrimary != rhs.isPrimary { return lhs.isPrimary }
            if lhs.label == "Più vicino" { return true }
            if rhs.label == "Più vicino" { return false }
            return lhs.route.expectedTravelTime < rhs.route.expectedTravelTime
        }
        .enumerated()
        .map { offset, choice in
            var updated = choice
            updated.id = offset
            return updated
        }
    }

    static func preferredRoute(from routes: [MKRoute]) -> MKRoute? {
        routes.min { lhs, rhs in
            if abs(lhs.expectedTravelTime - rhs.expectedTravelTime) > 20 {
                return lhs.expectedTravelTime < rhs.expectedTravelTime
            }
            return lhs.distance < rhs.distance
        }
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
