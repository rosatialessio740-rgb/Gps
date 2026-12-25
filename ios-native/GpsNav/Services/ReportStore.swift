import CoreLocation
import Foundation

final class ReportStore: ObservableObject {
    @Published private(set) var reports: [RoadReport] = []

    init() {
        reports = Persistence.loadReports()
    }

    func add(kind: ReportKind, coordinate: CLLocationCoordinate2D, maxspeedKmh: Int? = nil) {
        prune()
        let report = RoadReport(
            id: UUID(),
            kind: kind,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            createdAt: Date(),
            confirmations: 1,
            maxspeedKmh: maxspeedKmh
        )
        reports.insert(report, at: 0)
        persist()
    }

    func confirm(_ report: RoadReport) {
        guard let index = reports.firstIndex(where: { $0.id == report.id }) else { return }
        reports[index].confirmations += 1
        reports[index].createdAt = Date()
        persist()
    }

    func dismiss(_ report: RoadReport) {
        reports.removeAll { $0.id == report.id }
        persist()
    }

    func prune() {
        let fresh = reports.filter { !$0.isExpired }
        if fresh.count != reports.count {
            reports = fresh
            persist()
        }
    }

    private func persist() {
        Persistence.saveReports(reports)
    }
}
