import CoreLocation
import Foundation

enum Formatters {
    static func distance(_ meters: CLLocationDistance) -> String {
        if meters < 1000 {
            return "\(Int(meters.rounded())) m"
        }
        let km = meters / 1000
        if km < 10 {
            return String(format: "%.1f km", km).replacingOccurrences(of: ".", with: ",")
        }
        return "\(Int(km.rounded())) km"
    }

    static func duration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 {
            return "\(hours) h \(String(format: "%02d", minutes)) min"
        }
        if minutes == 0 {
            return "< 1 min"
        }
        return "\(minutes) min"
    }

    static func eta(after interval: TimeInterval) -> String {
        let date = Date().addingTimeInterval(interval)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func coordinate(_ coordinate: CLLocationCoordinate2D) -> String {
        String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
    }

    static func speed(_ metersPerSecond: CLLocationSpeed, unit: SpeedUnit) -> String {
        "\(unit.displaySpeed(fromMetersPerSecond: metersPerSecond)) \(unit.title)"
    }

    static func deltaDuration(_ interval: TimeInterval) -> String {
        let minutes = Int((interval / 60).rounded())
        if minutes == 0 { return "stesso tempo" }
        if minutes > 0 { return "+\(minutes) min" }
        return "\(minutes) min"
    }

    static func deltaDistance(_ meters: CLLocationDistance) -> String {
        if abs(meters) < 50 { return "stessa distanza" }
        let sign = meters > 0 ? "+" : "-"
        return sign + distance(abs(meters))
    }

    static func estimatedDriveTime(for distance: CLLocationDistance) -> String {
        duration(max(60, distance / 11.1))
    }
}
