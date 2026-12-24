import MapKit
import SwiftUI
import UIKit

struct MapView: UIViewRepresentable {
    @ObservedObject var model: AppModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.showsTraffic = true
        mapView.showsCompass = false
        mapView.showsScale = true
        mapView.isRotateEnabled = true
        mapView.isPitchEnabled = true
        mapView.pointOfInterestFilter = .includingAll
        mapView.userTrackingMode = .none

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.55
        mapView.addGestureRecognizer(longPress)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMapTap(_:)))
        tap.cancelsTouchesInView = false
        mapView.addGestureRecognizer(tap)

        context.coordinator.mapView = mapView
        context.coordinator.applyStyle(on: mapView, model: model)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.model = model
        context.coordinator.applyStyle(on: mapView, model: model)
        context.coordinator.syncOverlays(on: mapView)
        context.coordinator.syncProgress(on: mapView)
        context.coordinator.syncAnnotations(on: mapView)
        context.coordinator.updateCamera(on: mapView)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var model: AppModel
        weak var mapView: MKMapView?
        private var lastOverlayEpoch = -1
        private var lastProgressEpoch = -1
        private var lastAnnotationSignature = ""
        private var lastCameraEpoch = -1
        private var lastStyleKey = ""
        private var progressOverlays: [MKOverlay] = []

        init(model: AppModel) {
            self.model = model
        }

        func applyStyle(on mapView: MKMapView, model: AppModel) {
            let key = "\(model.settings.mapStyle.rawValue)-\(model.settings.appearance.rawValue)"
            guard key != lastStyleKey else { return }
            lastStyleKey = key
            switch model.settings.mapStyle {
            case .standard:
                mapView.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .default)
            case .satellite:
                mapView.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
            case .hybrid:
                mapView.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: .realistic)
            }
            mapView.overrideUserInterfaceStyle = model.settings.appearance.userInterfaceStyle
            mapView.showsTraffic = model.settings.mapStyle != .satellite
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let mapView else { return }
            let point = gesture.location(in: mapView)
            let coordinate = mapView.convert(point, toCoordinateFrom: mapView)
            Task { @MainActor in
                Keyboard.dismiss()
                self.model.handleLongPress(coordinate)
            }
        }

        @objc func handleMapTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended else { return }
            Task { @MainActor in
                self.model.handleMapTap()
            }
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            if mapView.gestureRecognizers?.contains(where: { $0.state == .began || $0.state == .changed }) == true {
                Task { @MainActor in
                    self.model.userDidPanMap()
                }
            }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let region = mapView.region
            Task { @MainActor in
                self.model.mapRegionDidChange(region)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polyline = overlay as? RoutePolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.lineJoin = .round
                renderer.lineCap = .round
                switch polyline.kind {
                case .traveledCasing:
                    renderer.strokeColor = UIColor.systemGray
                    renderer.lineWidth = 11
                case .traveled:
                    renderer.strokeColor = UIColor.systemGray2
                    renderer.lineWidth = 7
                case .remainingCasing:
                    renderer.strokeColor = UIColor(red: 0.02, green: 0.28, blue: 0.62, alpha: 1)
                    renderer.lineWidth = model.phase == .navigating ? 12 : 10
                case .remaining:
                    renderer.strokeColor = UIColor(red: 0.10, green: 0.62, blue: 0.98, alpha: 1)
                    renderer.lineWidth = model.phase == .navigating ? 8 : 6.5
                case .alternativeCasing:
                    renderer.strokeColor = UIColor.systemGray3
                    renderer.lineWidth = 8
                case .alternative:
                    renderer.strokeColor = UIColor(red: 0.55, green: 0.68, blue: 0.86, alpha: 0.9)
                    renderer.lineWidth = 5
                }
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }

            if let destination = annotation as? DestinationAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "destination") as? DestinationAnnotationView
                    ?? DestinationAnnotationView(annotation: destination, reuseIdentifier: "destination")
                view.annotation = destination
                return view
            }

            if let result = annotation as? SearchResultAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "search") as? MKMarkerAnnotationView
                    ?? MKMarkerAnnotationView(annotation: result, reuseIdentifier: "search")
                view.annotation = result
                view.markerTintColor = UIColor.systemBlue
                view.glyphImage = UIImage(systemName: "mappin")
                view.canShowCallout = true
                return view
            }

            if let badge = annotation as? RouteBadgeAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "badge") as? MKMarkerAnnotationView
                    ?? MKMarkerAnnotationView(annotation: badge, reuseIdentifier: "badge")
                view.annotation = badge
                view.markerTintColor = badge.routeIndex == model.selectedRouteIndex ? UIColor.systemBlue : UIColor.systemGray
                view.glyphText = badge.title
                view.canShowCallout = true
                return view
            }

            if let camera = annotation as? CameraAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "camera") as? CameraAnnotationView
                    ?? CameraAnnotationView(annotation: camera, reuseIdentifier: "camera")
                view.annotation = camera
                view.configure(limit: camera.camera.maxspeedKmh)
                return view
            }

            if let report = annotation as? ReportAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "report") as? MKMarkerAnnotationView
                    ?? MKMarkerAnnotationView(annotation: report, reuseIdentifier: "report")
                view.annotation = report
                view.markerTintColor = UIColor(report.report.kind.tint)
                view.glyphImage = UIImage(systemName: report.report.kind.symbolName)
                view.canShowCallout = true
                return view
            }

            return nil
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            if let report = view.annotation as? ReportAnnotation {
                Task { @MainActor in
                    self.model.selectedReport = report.report
                }
            }
            if let destination = view.annotation as? DestinationAnnotation {
                Task { @MainActor in
                    if self.model.selectedPlace != nil {
                        self.model.showPlaceSheet = true
                    }
                }
            }
            if let result = view.annotation as? SearchResultAnnotation {
                Task { @MainActor in
                    self.model.present(result.place)
                }
            }
            if let badge = view.annotation as? RouteBadgeAnnotation {
                Task { @MainActor in
                    self.model.selectRoute(badge.routeIndex)
                }
            }
        }

        func syncOverlays(on mapView: MKMapView) {
            guard lastOverlayEpoch != model.overlayEpoch else { return }
            lastOverlayEpoch = model.overlayEpoch
            lastProgressEpoch = -1
            mapView.removeOverlays(mapView.overlays)
            progressOverlays = []

            if model.phase == .navigating {
                addAlternativeOverlays(on: mapView, includeSelected: false)
                syncProgress(on: mapView)
            } else {
                for choice in model.routes.reversed() {
                    let selected = choice.id == model.selectedRouteIndex
                    addRoute(
                        choice.route.polyline,
                        kind: selected ? .remaining : .alternative,
                        casing: selected ? .remainingCasing : .alternativeCasing,
                        index: choice.id,
                        primary: selected,
                        on: mapView
                    )
                }
            }
        }

        func syncProgress(on mapView: MKMapView) {
            guard model.phase == .navigating else { return }
            guard lastProgressEpoch != model.progressEpoch else { return }
            lastProgressEpoch = model.progressEpoch
            if !progressOverlays.isEmpty {
                mapView.removeOverlays(progressOverlays)
                progressOverlays = []
            }
            if let traveled = makePolyline(model.traveledPath, kind: .traveledCasing, index: 0, primary: true) {
                mapView.addOverlay(traveled, level: .aboveRoads)
                progressOverlays.append(traveled)
            }
            if let traveled = makePolyline(model.traveledPath, kind: .traveled, index: 0, primary: true) {
                mapView.addOverlay(traveled, level: .aboveRoads)
                progressOverlays.append(traveled)
            }
            let remaining = model.remainingPath.isEmpty ? model.selectedRoute.map { Geo.coordinates(of: $0.polyline) } ?? [] : model.remainingPath
            if let casing = makePolyline(remaining, kind: .remainingCasing, index: 0, primary: true) {
                mapView.addOverlay(casing, level: .aboveRoads)
                progressOverlays.append(casing)
            }
            if let line = makePolyline(remaining, kind: .remaining, index: 0, primary: true) {
                mapView.addOverlay(line, level: .aboveRoads)
                progressOverlays.append(line)
            }
        }

        func syncAnnotations(on mapView: MKMapView) {
            let signature = annotationSignature()
            guard signature != lastAnnotationSignature else { return }
            lastAnnotationSignature = signature

            let existing = mapView.annotations.filter { !($0 is MKUserLocation) }
            mapView.removeAnnotations(existing)

            if let place = model.selectedPlace {
                mapView.addAnnotation(DestinationAnnotation(place: place))
            }
            if model.searchExpanded || !model.categoryResults.isEmpty {
                mapView.addAnnotations(model.categoryResults.map(SearchResultAnnotation.init(place:)))
            }
            if model.phase != .navigating {
                for choice in model.routes {
                    let path = Geo.coordinates(of: choice.route.polyline)
                    if let mid = Geo.midpoint(of: path) {
                        mapView.addAnnotation(
                            RouteBadgeAnnotation(
                                routeIndex: choice.id,
                                coordinate: mid,
                                title: choice.durationText,
                                subtitle: choice.deltaText ?? choice.label
                            )
                        )
                    }
                }
            }
            if model.settings.loadOSMCameras {
                mapView.addAnnotations(model.cameras.map(CameraAnnotation.init(camera:)))
            }
            mapView.addAnnotations(model.reportStore.reports.map(ReportAnnotation.init(report:)))
        }

        func updateCamera(on mapView: MKMapView) {
            if model.phase == .routePreview || model.overviewMode, let route = model.selectedRoute {
                if lastCameraEpoch != model.cameraEpoch {
                    lastCameraEpoch = model.cameraEpoch
                    let rect = route.polyline.boundingMapRect
                    mapView.setVisibleMapRect(
                        rect,
                        edgePadding: UIEdgeInsets(top: 170, left: 36, bottom: 300, right: 36),
                        animated: true
                    )
                }
                return
            }

            guard lastCameraEpoch != model.cameraEpoch else { return }
            lastCameraEpoch = model.cameraEpoch
            guard let location = model.currentLocation else { return }

            let navigating = model.phase == .navigating
            let speed = max(0, model.currentSpeedMps)
            let followDistance = navigating ? min(1180, max(460, 430 + speed * 16)) : 1200
            let headingDistance = navigating ? min(980, max(380, 360 + speed * 14)) : 900

            switch model.followMode {
            case .free:
                break
            case .follow:
                let camera = MKMapCamera(
                    lookingAtCenter: location.coordinate,
                    fromDistance: followDistance,
                    pitch: navigating ? 42 : 0,
                    heading: 0
                )
                mapView.setCamera(camera, animated: true)
            case .heading:
                let heading = model.currentHeading ?? mapView.camera.heading
                let camera = MKMapCamera(
                    lookingAtCenter: location.coordinate,
                    fromDistance: headingDistance,
                    pitch: navigating ? 58 : 48,
                    heading: heading
                )
                mapView.setCamera(camera, animated: true)
            }
        }

        private func addAlternativeOverlays(on mapView: MKMapView, includeSelected: Bool) {
            for choice in model.routes where includeSelected || choice.id != model.selectedRouteIndex {
                addRoute(
                    choice.route.polyline,
                    kind: .alternative,
                    casing: .alternativeCasing,
                    index: choice.id,
                    primary: false,
                    on: mapView
                )
            }
        }

        private func addRoute(
            _ polyline: MKPolyline,
            kind: RouteStrokeKind,
            casing: RouteStrokeKind,
            index: Int,
            primary: Bool,
            on mapView: MKMapView
        ) {
            let coords = Geo.coordinates(of: polyline)
            if let casingLine = makePolyline(coords, kind: casing, index: index, primary: primary) {
                mapView.addOverlay(casingLine, level: .aboveRoads)
            }
            if let line = makePolyline(coords, kind: kind, index: index, primary: primary) {
                mapView.addOverlay(line, level: .aboveRoads)
            }
        }

        private func makePolyline(
            _ coordinates: [CLLocationCoordinate2D],
            kind: RouteStrokeKind,
            index: Int,
            primary: Bool
        ) -> RoutePolyline? {
            guard coordinates.count >= 2 else { return nil }
            var coords = coordinates
            let polyline = RoutePolyline(coordinates: &coords, count: coords.count)
            polyline.kind = kind
            polyline.routeIndex = index
            polyline.isPrimary = primary
            return polyline
        }

        private func annotationSignature() -> String {
            let destination = model.selectedPlace?.id ?? "-"
            let cameras = model.settings.loadOSMCameras ? model.cameras.map(\.id).joined(separator: ",") : ""
            let reports = model.reportStore.reports.map(\.id.uuidString).joined(separator: ",")
            let results = model.categoryResults.map(\.id).joined(separator: ",")
            let badges = model.routes.map { "\($0.id)-\($0.durationText)" }.joined(separator: ",")
            return "\(destination)|\(cameras)|\(reports)|\(results)|\(badges)|\(model.overlayEpoch)|\(model.searchExpanded)"
        }
    }
}

final class DestinationAnnotationView: MKAnnotationView {
    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 42, height: 52)
        centerOffset = CGPoint(x: 0, y: -22)
        backgroundColor = .clear
        canShowCallout = true

        let pin = UIView(frame: CGRect(x: 3, y: 0, width: 36, height: 36))
        pin.backgroundColor = UIColor(red: 0.90, green: 0.18, blue: 0.22, alpha: 1)
        pin.layer.cornerRadius = 18
        pin.layer.borderColor = UIColor.white.cgColor
        pin.layer.borderWidth = 2
        addSubview(pin)

        let icon = UIImageView(image: UIImage(systemName: "flag.checkered"))
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.frame = CGRect(x: 8, y: 8, width: 20, height: 20)
        pin.addSubview(icon)

        let stem = UIView(frame: CGRect(x: 19, y: 34, width: 4, height: 14))
        stem.backgroundColor = UIColor(red: 0.90, green: 0.18, blue: 0.22, alpha: 1)
        stem.layer.cornerRadius = 2
        addSubview(stem)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class CameraAnnotationView: MKAnnotationView {
    private let badge = UILabel()
    private let icon = UIImageView()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 46, height: 54)
        centerOffset = CGPoint(x: 0, y: -18)
        backgroundColor = .clear

        let circle = UIView(frame: CGRect(x: 3, y: 0, width: 40, height: 40))
        circle.backgroundColor = UIColor(red: 0.96, green: 0.45, blue: 0.10, alpha: 1)
        circle.layer.cornerRadius = 20
        circle.layer.borderColor = UIColor.white.cgColor
        circle.layer.borderWidth = 2
        addSubview(circle)

        icon.image = UIImage(systemName: "camera.fill")
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.frame = CGRect(x: 11, y: 10, width: 24, height: 20)
        circle.addSubview(icon)

        badge.frame = CGRect(x: 4, y: 36, width: 38, height: 16)
        badge.backgroundColor = .white
        badge.textColor = .black
        badge.font = .boldSystemFont(ofSize: 10)
        badge.textAlignment = .center
        badge.layer.cornerRadius = 8
        badge.clipsToBounds = true
        addSubview(badge)
        canShowCallout = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(limit: Int?) {
        if let limit {
            badge.isHidden = false
            badge.text = "\(limit)"
        } else {
            badge.isHidden = true
        }
    }
}
