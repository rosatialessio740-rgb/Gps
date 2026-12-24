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
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.isRotateEnabled = true
        mapView.isPitchEnabled = true
        mapView.pointOfInterestFilter = .includingAll
        mapView.userTrackingMode = .none

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.55
        mapView.addGestureRecognizer(longPress)

        context.coordinator.mapView = mapView
        context.coordinator.applyStyle(on: mapView, model: model)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.model = model
        context.coordinator.applyStyle(on: mapView, model: model)
        context.coordinator.syncOverlays(on: mapView)
        context.coordinator.syncAnnotations(on: mapView)
        context.coordinator.updateCamera(on: mapView)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var model: AppModel
        weak var mapView: MKMapView?
        private var lastOverlayEpoch = -1
        private var lastAnnotationSignature = ""
        private var lastCameraEpoch = -1
        private var lastStyleKey = ""
        private var isProgrammaticChange = false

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

        init(model: AppModel) {
            self.model = model
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let mapView else { return }
            let point = gesture.location(in: mapView)
            let coordinate = mapView.convert(point, toCoordinateFrom: mapView)
            Task { @MainActor in
                self.model.handleLongPress(coordinate)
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
                if polyline.isPrimary {
                    renderer.strokeColor = UIColor(red: 0.04, green: 0.48, blue: 0.96, alpha: 1)
                    renderer.lineWidth = model.phase == .navigating ? 9 : 7
                } else {
                    renderer.strokeColor = UIColor(red: 0.45, green: 0.62, blue: 0.86, alpha: 0.85)
                    renderer.lineWidth = 5
                }
                renderer.lineJoin = .round
                renderer.lineCap = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }

            if let destination = annotation as? DestinationAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "destination") as? MKMarkerAnnotationView
                    ?? MKMarkerAnnotationView(annotation: destination, reuseIdentifier: "destination")
                view.annotation = destination
                view.markerTintColor = UIColor(red: 0.90, green: 0.18, blue: 0.22, alpha: 1)
                view.glyphImage = UIImage(systemName: "flag.fill")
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
                    if let place = self.model.selectedPlace, place.name == destination.title {
                        self.model.showPlaceSheet = true
                    }
                }
            }
        }

        func syncOverlays(on mapView: MKMapView) {
            guard lastOverlayEpoch != model.overlayEpoch else { return }
            lastOverlayEpoch = model.overlayEpoch
            mapView.removeOverlays(mapView.overlays)

            if model.phase == .navigating, let route = model.selectedRoute ?? model.routes.first?.route {
                let polyline = RoutePolyline(points: route.polyline.points(), count: route.polyline.pointCount)
                polyline.isPrimary = true
                polyline.routeIndex = 0
                mapView.addOverlay(polyline, level: .aboveRoads)
            } else {
                for choice in model.routes.reversed() {
                    let polyline = RoutePolyline(points: choice.route.polyline.points(), count: choice.route.polyline.pointCount)
                    polyline.isPrimary = choice.id == model.selectedRouteIndex
                    polyline.routeIndex = choice.id
                    mapView.addOverlay(polyline, level: .aboveRoads)
                }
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
            if model.settings.loadOSMCameras {
                mapView.addAnnotations(model.cameras.map(CameraAnnotation.init(camera:)))
            }
            mapView.addAnnotations(model.reportStore.reports.map(ReportAnnotation.init(report:)))
        }

        func updateCamera(on mapView: MKMapView) {
            if model.phase == .routePreview || model.overviewMode, let route = model.selectedRoute {
                if lastCameraEpoch != model.cameraEpoch {
                    lastCameraEpoch = model.cameraEpoch
                    isProgrammaticChange = true
                    let rect = route.polyline.boundingMapRect
                    mapView.setVisibleMapRect(
                        rect,
                        edgePadding: UIEdgeInsets(top: 160, left: 40, bottom: 280, right: 40),
                        animated: true
                    )
                }
                return
            }

            guard lastCameraEpoch != model.cameraEpoch else { return }
            lastCameraEpoch = model.cameraEpoch

            guard let location = model.currentLocation else { return }
            isProgrammaticChange = true

            switch model.followMode {
            case .free:
                break
            case .follow:
                let camera = MKMapCamera(
                    lookingAtCenter: location.coordinate,
                    fromDistance: model.phase == .navigating ? 900 : 1200,
                    pitch: model.phase == .navigating ? 45 : 0,
                    heading: 0
                )
                mapView.setCamera(camera, animated: true)
            case .heading:
                let heading = model.currentHeading ?? mapView.camera.heading
                let camera = MKMapCamera(
                    lookingAtCenter: location.coordinate,
                    fromDistance: model.phase == .navigating ? 650 : 900,
                    pitch: 60,
                    heading: heading
                )
                mapView.setCamera(camera, animated: true)
            }
        }

        private func annotationSignature() -> String {
            let destination = model.selectedPlace?.id ?? "-"
            let cameras = model.settings.loadOSMCameras ? model.cameras.map(\.id).joined(separator: ",") : ""
            let reports = model.reportStore.reports.map(\.id.uuidString).joined(separator: ",")
            return "\(destination)|\(cameras)|\(reports)|\(model.overlayEpoch)"
        }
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
