import CoreLocation
import Foundation
import MapKit

final class CameraService {
    private let mirrors = [
        "https://overpass-api.de/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.private.coffee/api/interpreter"
    ]

    private var lastFetchAt: Date = .distantPast
    private var lastRegion: MKCoordinateRegion?
    private var inFlight = false

    func cachedCameras() -> [SpeedCamera] {
        Persistence.loadCameraCache()?.cameras ?? []
    }

    func fetchIfNeeded(around region: MKCoordinateRegion, force: Bool = false) async -> [SpeedCamera] {
        if inFlight {
            return cachedCameras()
        }

        if !force, let cache = Persistence.loadCameraCache(), cacheContains(cache, region: region), Date().timeIntervalSince(cache.fetchedAt) < 60 * 30 {
            return cache.cameras
        }

        if !force, Date().timeIntervalSince(lastFetchAt) < 12, let lastRegion, similar(lastRegion, region) {
            return cachedCameras()
        }

        inFlight = true
        defer { inFlight = false }

        let box = padded(region)
        let query = """
        [out:json][timeout:20];
        (
          node["highway"="speed_camera"](\(box.south),\(box.west),\(box.north),\(box.east));
          node["enforcement"="maxspeed"](\(box.south),\(box.west),\(box.north),\(box.east));
          node["traffic_enforcement"="maxspeed"](\(box.south),\(box.west),\(box.north),\(box.east));
        );
        out tags;
        """

        for mirror in mirrors {
            if let cameras = await request(query: query, urlString: mirror) {
                lastFetchAt = Date()
                lastRegion = region
                let merged = merge(existing: cachedCameras(), incoming: cameras, box: box)
                Persistence.saveCameraCache(
                    CameraCache(
                        fetchedAt: Date(),
                        south: box.south,
                        west: box.west,
                        north: box.north,
                        east: box.east,
                        cameras: merged
                    )
                )
                return merged
            }
        }

        lastFetchAt = Date()
        return cachedCameras()
    }

    private func request(query: String, urlString: String) async -> [SpeedCamera]? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 18
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("GpsNav/1.0 (iOS; contact: gpsnav)", forHTTPHeaderField: "User-Agent")
        let body = "data=" + (query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query)
        request.httpBody = body.data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let decoded = try JSONDecoder().decode(OverpassResponse.self, from: data)
            return decoded.elements.compactMap(Self.camera(from:))
        } catch {
            return nil
        }
    }

    private static func camera(from element: OverpassElement) -> SpeedCamera? {
        guard let lat = element.lat, let lon = element.lon else { return nil }
        let tags = element.tags ?? [:]
        let maxspeed = parseMaxspeed(tags["maxspeed"] ?? tags["maxspeed:forward"] ?? tags["maxspeed:backward"])
        return SpeedCamera(
            id: "osm-\(element.id)",
            latitude: lat,
            longitude: lon,
            maxspeedKmh: maxspeed,
            source: "osm"
        )
    }

    private static func parseMaxspeed(_ raw: String?) -> Int? {
        guard var value = raw?.lowercased(), !value.isEmpty else { return nil }
        if value.contains("mph") {
            let number = value.replacingOccurrences(of: "mph", with: "").trimmingCharacters(in: .whitespaces)
            if let mph = Double(number) {
                return Int((mph * 1.60934).rounded())
            }
        }
        value = value.replacingOccurrences(of: "km/h", with: "").replacingOccurrences(of: "kmh", with: "")
        let digits = value.split(separator: ";").first.map(String.init) ?? value
        return Int(digits.trimmingCharacters(in: .whitespaces))
    }

    private func merge(existing: [SpeedCamera], incoming: [SpeedCamera], box: BoundingBox) -> [SpeedCamera] {
        var map: [String: SpeedCamera] = [:]
        for camera in existing where !contains(box, camera.coordinate) {
            map[camera.id] = camera
        }
        for camera in incoming {
            map[camera.id] = camera
        }
        return Array(map.values)
    }

    private func padded(_ region: MKCoordinateRegion) -> BoundingBox {
        let latPad = max(region.span.latitudeDelta * 0.7, 0.04)
        let lonPad = max(region.span.longitudeDelta * 0.7, 0.04)
        return BoundingBox(
            south: region.center.latitude - latPad,
            west: region.center.longitude - lonPad,
            north: region.center.latitude + latPad,
            east: region.center.longitude + lonPad
        )
    }

    private func cacheContains(_ cache: CameraCache, region: MKCoordinateRegion) -> Bool {
        let box = padded(region)
        return cache.south <= box.south && cache.west <= box.west && cache.north >= box.north && cache.east >= box.east
    }

    private func similar(_ a: MKCoordinateRegion, _ b: MKCoordinateRegion) -> Bool {
        abs(a.center.latitude - b.center.latitude) < 0.02 && abs(a.center.longitude - b.center.longitude) < 0.02
    }

    private func contains(_ box: BoundingBox, _ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.latitude >= box.south && coordinate.latitude <= box.north && coordinate.longitude >= box.west && coordinate.longitude <= box.east
    }
}

private struct BoundingBox {
    var south: Double
    var west: Double
    var north: Double
    var east: Double
}

private struct OverpassResponse: Decodable {
    var elements: [OverpassElement]
}

private struct OverpassElement: Decodable {
    var id: Int64
    var lat: Double?
    var lon: Double?
    var tags: [String: String]?
}
