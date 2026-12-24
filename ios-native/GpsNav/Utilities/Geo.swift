import CoreLocation
import Foundation
import MapKit

enum Geo {
    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    static func coordinates(of polyline: MKPolyline) -> [CLLocationCoordinate2D] {
        var coords = Array(repeating: kCLLocationCoordinate2DInvalid, count: polyline.pointCount)
        polyline.getCoordinates(&coords, range: NSRange(location: 0, length: polyline.pointCount))
        return coords.filter { CLLocationCoordinate2DIsValid($0) }
    }

    static func bearing(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> CLLocationDirection {
        let lat1 = from.latitude * .pi / 180
        let lat2 = to.latitude * .pi / 180
        let dLon = (to.longitude - from.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let degrees = atan2(y, x) * 180 / .pi
        return fmod(degrees + 360, 360)
    }

    static func headingDelta(_ a: CLLocationDirection, _ b: CLLocationDirection) -> CLLocationDirection {
        let delta = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(delta, 360 - delta)
    }

    static func distanceToPolyline(_ coordinate: CLLocationCoordinate2D, polyline: MKPolyline) -> CLLocationDistance {
        distanceToPath(coordinate, path: coordinates(of: polyline))
    }

    static func distanceToPath(_ coordinate: CLLocationCoordinate2D, path: [CLLocationCoordinate2D]) -> CLLocationDistance {
        guard path.count >= 2 else {
            if let first = path.first { return distance(coordinate, first) }
            return .greatestFiniteMagnitude
        }
        var best = CLLocationDistance.greatestFiniteMagnitude
        for index in 0..<(path.count - 1) {
            best = min(best, distanceToSegment(coordinate, path[index], path[index + 1]))
        }
        return best
    }

    static func pathLength(_ path: [CLLocationCoordinate2D]) -> CLLocationDistance {
        guard path.count >= 2 else { return 0 }
        var total: CLLocationDistance = 0
        for index in 0..<(path.count - 1) {
            total += distance(path[index], path[index + 1])
        }
        return total
    }

    static func interpolate(path: [CLLocationCoordinate2D], distanceAlong: CLLocationDistance) -> (coordinate: CLLocationCoordinate2D, heading: CLLocationDirection, index: Int) {
        guard let first = path.first else {
            return (kCLLocationCoordinate2DInvalid, 0, 0)
        }
        if path.count == 1 || distanceAlong <= 0 {
            let heading = path.count > 1 ? bearing(from: path[0], to: path[1]) : 0
            return (first, heading, 0)
        }

        var remaining = distanceAlong
        for index in 0..<(path.count - 1) {
            let start = path[index]
            let end = path[index + 1]
            let segment = distance(start, end)
            if remaining <= segment || index == path.count - 2 {
                let fraction = segment > 0 ? min(1, remaining / segment) : 1
                let coordinate = CLLocationCoordinate2D(
                    latitude: start.latitude + (end.latitude - start.latitude) * fraction,
                    longitude: start.longitude + (end.longitude - start.longitude) * fraction
                )
                return (coordinate, bearing(from: start, to: end), index)
            }
            remaining -= segment
        }
        let last = path[path.count - 1]
        let previous = path[path.count - 2]
        return (last, bearing(from: previous, to: last), path.count - 2)
    }

    static func remainingDistance(from coordinate: CLLocationCoordinate2D, path: [CLLocationCoordinate2D]) -> CLLocationDistance {
        guard path.count >= 2 else { return 0 }
        var bestDistance = CLLocationDistance.greatestFiniteMagnitude
        var bestIndex = 0
        var bestPoint = path[0]

        for index in 0..<(path.count - 1) {
            let projected = projectedPoint(coordinate, path[index], path[index + 1])
            let dist = distance(coordinate, projected)
            if dist < bestDistance {
                bestDistance = dist
                bestIndex = index
                bestPoint = projected
            }
        }

        var remaining = distance(bestPoint, path[bestIndex + 1])
        if bestIndex + 1 < path.count - 1 {
            for index in (bestIndex + 1)..<(path.count - 1) {
                remaining += distance(path[index], path[index + 1])
            }
        }
        return remaining
    }

    static func isApproaching(
        user: CLLocationCoordinate2D,
        heading: CLLocationDirection?,
        target: CLLocationCoordinate2D
    ) -> Bool {
        guard let heading, heading >= 0 else { return true }
        let toward = bearing(from: user, to: target)
        return headingDelta(heading, toward) <= 95
    }

    private static func distanceToSegment(
        _ point: CLLocationCoordinate2D,
        _ start: CLLocationCoordinate2D,
        _ end: CLLocationCoordinate2D
    ) -> CLLocationDistance {
        distance(point, projectedPoint(point, start, end))
    }

    private static func projectedPoint(
        _ point: CLLocationCoordinate2D,
        _ start: CLLocationCoordinate2D,
        _ end: CLLocationCoordinate2D
    ) -> CLLocationCoordinate2D {
        let ax = start.longitude
        let ay = start.latitude
        let bx = end.longitude
        let by = end.latitude
        let px = point.longitude
        let py = point.latitude
        let dx = bx - ax
        let dy = by - ay
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared == 0 { return start }
        let t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / lengthSquared))
        return CLLocationCoordinate2D(latitude: ay + t * dy, longitude: ax + t * dx)
    }
}
