import CoreLocation
import Foundation
import MapKit

struct RouteSnap {
    var coordinate: CLLocationCoordinate2D
    var segmentIndex: Int
    var fraction: Double
    var distanceAlong: CLLocationDistance
    var remainingDistance: CLLocationDistance
    var distanceFromRoute: CLLocationDistance
}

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
        snap(coordinate, path: path, minimumIndex: 0, constrainForward: false).distanceFromRoute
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
        snap(coordinate, path: path, minimumIndex: 0, constrainForward: false).remainingDistance
    }

    static func snap(
        _ coordinate: CLLocationCoordinate2D,
        path: [CLLocationCoordinate2D],
        minimumIndex: Int,
        constrainForward: Bool = true
    ) -> RouteSnap {
        guard path.count >= 2 else {
            let point = path.first ?? coordinate
            return RouteSnap(
                coordinate: point,
                segmentIndex: 0,
                fraction: 0,
                distanceAlong: 0,
                remainingDistance: 0,
                distanceFromRoute: distance(coordinate, point)
            )
        }

        let startIndex = constrainForward ? max(0, min(minimumIndex, path.count - 2) - 1) : 0
        let endIndex = constrainForward ? min(path.count - 2, max(minimumIndex, 0) + 48) : path.count - 2

        var bestDistance = CLLocationDistance.greatestFiniteMagnitude
        var bestIndex = startIndex
        var bestFraction = 0.0
        var bestPoint = path[startIndex]

        for index in startIndex...endIndex {
            let projection = project(coordinate, onto: path[index], and: path[index + 1])
            if projection.distance < bestDistance {
                bestDistance = projection.distance
                bestIndex = index
                bestFraction = projection.fraction
                bestPoint = projection.coordinate
            }
        }

        if constrainForward, bestDistance > 80 {
            return snap(coordinate, path: path, minimumIndex: 0, constrainForward: false)
        }

        var traveled: CLLocationDistance = 0
        if bestIndex > 0 {
            for index in 0..<bestIndex {
                traveled += distance(path[index], path[index + 1])
            }
        }
        traveled += distance(path[bestIndex], bestPoint)

        var remaining = distance(bestPoint, path[bestIndex + 1])
        if bestIndex + 1 < path.count - 1 {
            for index in (bestIndex + 1)..<(path.count - 1) {
                remaining += distance(path[index], path[index + 1])
            }
        }

        return RouteSnap(
            coordinate: bestPoint,
            segmentIndex: bestIndex,
            fraction: bestFraction,
            distanceAlong: traveled,
            remainingDistance: remaining,
            distanceFromRoute: bestDistance
        )
    }

    static func split(path: [CLLocationCoordinate2D], snap: RouteSnap) -> (traveled: [CLLocationCoordinate2D], remaining: [CLLocationCoordinate2D]) {
        guard path.count >= 2 else { return (path, path) }
        var traveled = Array(path.prefix(snap.segmentIndex + 1))
        if traveled.last.map({ distance($0, snap.coordinate) > 0.8 }) ?? true {
            traveled.append(snap.coordinate)
        }
        var remaining = [snap.coordinate]
        if snap.segmentIndex + 1 < path.count {
            remaining.append(contentsOf: path.suffix(from: snap.segmentIndex + 1))
        }
        if traveled.count < 2, let first = path.first {
            traveled = [first, snap.coordinate]
        }
        if remaining.count < 2, let last = path.last {
            remaining = [snap.coordinate, last]
        }
        return (traveled, remaining)
    }

    static func midpoint(of path: [CLLocationCoordinate2D]) -> CLLocationCoordinate2D? {
        guard !path.isEmpty else { return nil }
        return interpolate(path: path, distanceAlong: pathLength(path) / 2).coordinate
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

    private static func project(
        _ coordinate: CLLocationCoordinate2D,
        onto start: CLLocationCoordinate2D,
        and end: CLLocationCoordinate2D
    ) -> (coordinate: CLLocationCoordinate2D, fraction: Double, distance: CLLocationDistance) {
        let point = MKMapPoint(coordinate)
        let a = MKMapPoint(start)
        let b = MKMapPoint(end)
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        let fraction: Double
        if lengthSquared == 0 {
            fraction = 0
        } else {
            fraction = max(0, min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        }
        let projected = MKMapPoint(x: a.x + dx * fraction, y: a.y + dy * fraction)
        let projectedCoordinate = projected.coordinate
        return (projectedCoordinate, fraction, distance(coordinate, projectedCoordinate))
    }
}
