import Combine
import CoreLocation
import Foundation
import MapKit

final class SearchService: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var query: String = ""
    @Published var suggestions: [SearchSuggestion] = []
    @Published var isSearching = false
    @Published var errorMessage: String?

    private let completer = MKLocalSearchCompleter()
    private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 41.9028, longitude: 12.4964),
        span: MKCoordinateSpan(latitudeDelta: 0.2, longitudeDelta: 0.2)
    )

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest, .query]
    }

    func updateRegion(_ region: MKCoordinateRegion) {
        self.region = region
        completer.region = region
    }

    func updateQuery(_ text: String) {
        query = text
        errorMessage = nil
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            suggestions = []
            completer.queryFragment = ""
            return
        }
        completer.region = region
        completer.queryFragment = trimmed
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        suggestions = completer.results.prefix(12).map { completion in
            SearchSuggestion(
                id: "\(completion.title)|\(completion.subtitle)",
                title: completion.title,
                subtitle: completion.subtitle,
                completion: completion
            )
        }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        errorMessage = "Ricerca non riuscita. Riprova."
    }

    func resolve(_ suggestion: SearchSuggestion) async -> PlaceSelection? {
        isSearching = true
        defer { isSearching = false }
        let request: MKLocalSearch.Request
        if let completion = suggestion.completion {
            request = MKLocalSearch.Request(completion: completion)
        } else {
            request = MKLocalSearch.Request()
            request.naturalLanguageQuery = [suggestion.title, suggestion.subtitle].filter { !$0.isEmpty }.joined(separator: " ")
        }
        request.region = region
        return await perform(request)
    }

    func search(query: String) async -> [PlaceSelection] {
        isSearching = true
        defer { isSearching = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = region
        request.resultTypes = [.pointOfInterest, .address]
        do {
            let response = try await MKLocalSearch(request: request).start()
            return response.mapItems.prefix(20).map(PlaceSelection.init(mapItem:))
        } catch {
            errorMessage = "Nessun risultato per “\(query)”."
            return []
        }
    }

    func reverseGeocode(_ coordinate: CLLocationCoordinate2D) async -> PlaceSelection {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if let placemark = try? await geocoder.reverseGeocodeLocation(location).first {
            let name = placemark.name ?? placemark.thoroughfare ?? "Punto sulla mappa"
            let subtitle = [placemark.thoroughfare, placemark.locality, placemark.administrativeArea]
                .compactMap { $0 }
                .joined(separator: ", ")
            return PlaceSelection(name: name, subtitle: subtitle.isEmpty ? Formatters.coordinate(coordinate) : subtitle, coordinate: coordinate)
        }
        return PlaceSelection(name: "Punto sulla mappa", subtitle: Formatters.coordinate(coordinate), coordinate: coordinate)
    }

    private func perform(_ request: MKLocalSearch.Request) async -> PlaceSelection? {
        do {
            let response = try await MKLocalSearch(request: request).start()
            if let item = response.mapItems.first {
                return PlaceSelection(mapItem: item)
            }
            errorMessage = "Luogo non trovato."
            return nil
        } catch {
            errorMessage = "Impossibile aprire questo luogo."
            return nil
        }
    }
}
