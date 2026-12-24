import Combine
import CoreLocation
import Foundation
import MapKit
import UIKit

@MainActor
final class AppModel: ObservableObject {
    @Published var phase: AppPhase = .browsing
    @Published var followMode: FollowMode = .follow
    @Published var settings: AppSettings
    @Published var favorites: [SavedPlace]
    @Published var recents: [SavedPlace]
    @Published var cameras: [SpeedCamera] = []
    @Published var selectedPlace: PlaceSelection?
    @Published var showPlaceSheet = false
    @Published var showSettings = false
    @Published var showReportPicker = false
    @Published var showAlternativesSheet = false
    @Published var selectedReport: RoadReport?
    @Published var searchExpanded = false
    @Published var categoryResults: [PlaceSelection] = []
    @Published var routes: [RouteChoice] = []
    @Published var selectedRouteIndex = 0
    @Published var isCalculatingRoute = false
    @Published var routeError: String?
    @Published var maneuver: ManeuverState?
    @Published var remainingDistance: CLLocationDistance = 0
    @Published var remainingTime: TimeInterval = 0
    @Published var overviewMode = false
    @Published var proximityAlert: ProximityAlert?
    @Published var tripSummary: TripSummary?
    @Published var mapRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 41.9028, longitude: 12.4964),
        span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
    )
    @Published var cameraEpoch = 0
    @Published var overlayEpoch = 0
    @Published var progressEpoch = 0
    @Published var statusMessage: String?
    @Published var isRerouting = false
    @Published var traveledPath: [CLLocationCoordinate2D] = []
    @Published var remainingPath: [CLLocationCoordinate2D] = []
    @Published var fasterRouteOffer: RouteChoice?

    let locationService = LocationService()
    let searchService = SearchService()
    let reportStore = ReportStore()
    let voiceService = VoiceService()
    let cameraService = CameraService()

    private var cancellables = Set<AnyCancellable>()
    private var started = false
    private var navigationRoute: MKRoute?
    private var routePath: [CLLocationCoordinate2D] = []
    private var stepPaths: [[CLLocationCoordinate2D]] = []
    private var currentStepIndex = 0
    private var lastRerouteAt: Date = .distantPast
    private var offRouteSince: Date?
    private var snapIndex = 0
    private var announcedManeuverKeys = Set<String>()
    private var spokenHazards = Set<String>()
    private var tripStartedAt: Date?
    private var tripDistance: CLLocationDistance = 0
    private var tripMaxSpeed: CLLocationSpeed = 0
    private var lastTripLocation: CLLocation?
    private var simulationTimer: Timer?
    private var simulationDistance: CLLocationDistance = 0
    private var simulatedLocation: CLLocation?
    private var simulatedHeading: CLLocationDirection = 0
    private var proximityTimer: Timer?
    private var lastAlternativeCheckAt: Date = .distantPast

    var currentLocation: CLLocation? {
        simulatedLocation ?? locationService.location
    }

    var currentHeading: CLLocationDirection? {
        if simulatedLocation != nil { return simulatedHeading }
        if let course = locationService.location?.course, course >= 0 { return course }
        return locationService.heading
    }

    var currentSpeedMps: CLLocationSpeed {
        if let simulatedLocation { return max(0, simulatedLocation.speed) }
        return max(0, locationService.location?.speed ?? 0)
    }

    var selectedRoute: MKRoute? {
        routes.first(where: { $0.id == selectedRouteIndex })?.route ?? routes.first?.route
    }

    var nearbySpeedLimit: Int? {
        guard let location = currentLocation else { return nil }
        let limitDistance: CLLocationDistance = 350
        let cameraLimit = cameras
            .map { ($0, Geo.distance(location.coordinate, $0.coordinate)) }
            .filter { $0.1 <= limitDistance }
            .sorted { $0.1 < $1.1 }
            .first?
            .0
            .maxspeedKmh
        let reportLimit = reportStore.reports
            .filter { $0.kind == .fixedCamera || $0.kind == .mobileCamera }
            .map { ($0, Geo.distance(location.coordinate, $0.coordinate)) }
            .filter { $0.1 <= limitDistance }
            .sorted { $0.1 < $1.1 }
            .first?
            .0
            .maxspeedKmh
        return cameraLimit ?? reportLimit
    }

    var isOverSpeedLimit: Bool {
        guard let limit = nearbySpeedLimit else { return false }
        let displayed = settings.speedUnit.displaySpeed(fromMetersPerSecond: currentSpeedMps)
        let limitDisplay = settings.speedUnit.displayLimit(limit)
        return displayed > limitDisplay + 1
    }

    init() {
        settings = Persistence.loadSettings()
        favorites = Persistence.loadFavorites()
        recents = Persistence.loadRecents()
        cameras = cameraService.cachedCameras()
        voiceService.apply(settings: settings)
    }

    func start() {
        guard !started else { return }
        started = true
        locationService.requestPermission()
        locationService.start()
        bind()
        startProximityTimer()
        if settings.loadOSMCameras {
            Task { await refreshCameras(force: true) }
        }
    }

    func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        mutate(&settings)
        Persistence.saveSettings(settings)
        voiceService.apply(settings: settings)
        if settings.loadOSMCameras {
            Task { await refreshCameras(force: false) }
        } else {
            cameras = []
            overlayEpoch += 1
        }
        if settings.audioMode == .muted {
            settings.voiceGuidanceEnabled = false
        }
        overlayEpoch += 1
        cameraEpoch += 1
    }

    func cycleFollowMode() {
        followMode = followMode.next
        cameraEpoch += 1
    }

    func recenter() {
        if followMode == .free {
            followMode = phase == .navigating ? .heading : .follow
        }
        cameraEpoch += 1
    }

    func expandSearch() {
        searchExpanded = true
        if let coordinate = currentLocation?.coordinate {
            searchService.bias(to: coordinate)
        }
    }

    func collapseSearch() {
        Keyboard.dismiss()
        searchExpanded = false
        searchService.updateQuery("")
        categoryResults = []
        overlayEpoch += 1
    }

    func handleMapTap() {
        Keyboard.dismiss()
        if searchExpanded {
            collapseSearch()
        }
    }

    func selectSuggestion(_ suggestion: SearchSuggestion) {
        Keyboard.dismiss()
        Haptics.tap()
        Task {
            if let place = await searchService.resolve(suggestion) {
                present(place)
            } else if searchService.errorMessage == nil {
                statusMessage = "Luogo non trovato."
            }
        }
    }

    func submitSearch() {
        Keyboard.dismiss()
        Task {
            searchExpanded = true
            categoryResults = await searchService.search(query: searchService.query)
            overlayEpoch += 1
            if categoryResults.isEmpty, searchService.errorMessage == nil, searchService.emptyMessage == nil {
                searchService.emptyMessage = "Nessun risultato. Prova con un altro nome o indirizzo."
            }
        }
    }

    func searchCategory(_ category: SearchCategory) {
        Keyboard.dismiss()
        Haptics.tap()
        Task {
            searchExpanded = true
            searchService.updateQuery("")
            if category == .services {
                categoryResults = nearbyCameraPlaces()
                if categoryResults.isEmpty {
                    searchService.emptyMessage = "Nessun autovelox in zona. Avvicinati o attiva il caricamento OSM."
                }
            } else {
                if let coordinate = currentLocation?.coordinate {
                    searchService.bias(to: coordinate)
                }
                categoryResults = await searchService.search(query: category.query)
            }
            overlayEpoch += 1
        }
    }

    func present(_ place: PlaceSelection) {
        Keyboard.dismiss()
        selectedPlace = place
        showPlaceSheet = true
        searchExpanded = false
        rememberRecent(place)
        overlayEpoch += 1
        cameraEpoch += 1
    }

    func navigateDirectly(to place: PlaceSelection) {
        Keyboard.dismiss()
        Haptics.select()
        selectedPlace = place
        showPlaceSheet = false
        searchExpanded = false
        rememberRecent(place)
        Task {
            await calculateRoutes(to: place)
            if !routes.isEmpty {
                startNavigation()
            }
        }
    }

    func handleLongPress(_ coordinate: CLLocationCoordinate2D) {
        Task {
            let place = await searchService.reverseGeocode(coordinate)
            present(place)
        }
    }

    func toggleFavorite(_ place: PlaceSelection) {
        if let index = favorites.firstIndex(where: { Geo.distance($0.coordinate, place.coordinate) < 25 && $0.kind == .custom }) {
            favorites.remove(at: index)
        } else {
            favorites.append(
                SavedPlace(name: place.name, subtitle: place.subtitle, coordinate: place.coordinate, kind: .custom)
            )
        }
        Persistence.saveFavorites(favorites)
    }

    func removeFavorite(_ place: SavedPlace) {
        favorites.removeAll { $0.id == place.id }
        Persistence.saveFavorites(favorites)
    }

    func removeRecent(_ place: SavedPlace) {
        recents.removeAll { $0.id == place.id }
        Persistence.saveRecents(recents)
    }

    func isFavorite(_ place: PlaceSelection) -> Bool {
        favorites.contains { Geo.distance($0.coordinate, place.coordinate) < 25 }
    }

    func saveSpecialFavorite(_ place: PlaceSelection, kind: FavoriteKind) {
        favorites.removeAll { $0.kind == kind }
        favorites.insert(
            SavedPlace(
                name: kind == .home ? "Casa" : "Lavoro",
                subtitle: place.subtitle,
                coordinate: place.coordinate,
                kind: kind
            ),
            at: 0
        )
        Persistence.saveFavorites(favorites)
    }

    func openFavorite(_ kind: FavoriteKind) {
        if let place = favorites.first(where: { $0.kind == kind }) {
            present(PlaceSelection(saved: place))
        } else {
            statusMessage = kind == .home ? "Cerca un luogo e salvalo come Casa." : "Cerca un luogo e salvalo come Lavoro."
            expandSearch()
        }
    }

    func requestDirections(to place: PlaceSelection) {
        selectedPlace = place
        showPlaceSheet = false
        Task { await calculateRoutes(to: place) }
    }

    func calculateRoutes(to place: PlaceSelection) async {
        guard let origin = currentLocation?.coordinate else {
            routeError = RouteError.missingOrigin.localizedDescription
            phase = .routePreview
            return
        }
        isCalculatingRoute = true
        routeError = nil
        phase = .routePreview
        followMode = .free
        overviewMode = true
        do {
            let destination = place.mapItem ?? MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
            destination.name = place.name
            let calculated = try await RouteService.calculate(
                from: origin,
                to: destination,
                avoidTolls: settings.avoidTolls,
                avoidHighways: settings.avoidHighways
            )
            routes = RouteService.labeledChoices(from: calculated)
            selectedRouteIndex = routes.first?.id ?? 0
            overlayEpoch += 1
            cameraEpoch += 1
        } catch {
            routes = []
            routeError = (error as? LocalizedError)?.errorDescription ?? "Impossibile calcolare il percorso."
        }
        isCalculatingRoute = false
    }

    func selectRoute(_ index: Int) {
        selectedRouteIndex = index
        overlayEpoch += 1
        cameraEpoch += 1
        if phase == .navigating, let choice = routes.first(where: { $0.id == index }) {
            applyNavigationRoute(choice.route, announce: true)
        }
    }

    func startNavigation() {
        guard let route = selectedRoute, selectedPlace != nil else { return }
        applyNavigationRoute(route, announce: false)
        announcedManeuverKeys = []
        spokenHazards = []
        remainingDistance = route.distance
        remainingTime = route.expectedTravelTime
        tripStartedAt = Date()
        tripDistance = 0
        tripMaxSpeed = 0
        lastTripLocation = currentLocation
        overviewMode = false
        followMode = .heading
        phase = .navigating
        UIApplication.shared.isIdleTimerDisabled = true
        locationService.setNavigating(true)
        voiceService.prepareSession()
        Haptics.success()
        updateManeuver()
        speakGuidance(start: true)
        if settings.simulationMode {
            startSimulation()
        } else if let location = currentLocation {
            updateRouteProgress(with: location)
        }
        cameraEpoch += 1
        overlayEpoch += 1
    }

    func stopNavigation(arrived: Bool) {
        simulationTimer?.invalidate()
        simulationTimer = nil
        simulatedLocation = nil
        let duration = Date().timeIntervalSince(tripStartedAt ?? Date())
        let average = duration > 1 ? tripDistance / duration : 0
        tripSummary = TripSummary(
            destinationName: selectedPlace?.name ?? "Destinazione",
            distanceMeters: tripDistance,
            duration: duration,
            maxSpeedMps: tripMaxSpeed,
            averageSpeedMps: average,
            arrived: arrived
        )
        phase = .browsing
        maneuver = nil
        overviewMode = false
        followMode = .follow
        UIApplication.shared.isIdleTimerDisabled = false
        locationService.setNavigating(false)
        if arrived {
            voiceService.speakClips(["arrived"], fallbackText: "Sei arrivato a destinazione. Buon arrivo!", interrupt: true)
            voiceService.requestDeactivateWhenIdle()
        } else {
            voiceService.deactivateSession()
        }
        navigationRoute = nil
        routes = []
        traveledPath = []
        remainingPath = []
        fasterRouteOffer = nil
        showAlternativesSheet = false
        overlayEpoch += 1
        cameraEpoch += 1
    }

    func toggleOverview() {
        overviewMode.toggle()
        followMode = overviewMode ? .free : .heading
        cameraEpoch += 1
    }

    func cycleAudioMode() {
        updateSettings { settings in
            settings.audioMode = settings.audioMode.next
            settings.voiceGuidanceEnabled = settings.audioMode.allowsVoice
        }
    }

    func submitReport(_ kind: ReportKind) {
        let coordinate = currentLocation?.coordinate ?? mapRegion.center
        reportStore.add(kind: kind, coordinate: coordinate)
        showReportPicker = false
        overlayEpoch += 1
        Haptics.success()
        statusMessage = "Segnalazione inviata: \(kind.title)"
    }

    func confirmSelectedReport() {
        if let selectedReport {
            reportStore.confirm(selectedReport)
        }
        selectedReport = nil
        overlayEpoch += 1
    }

    func dismissSelectedReport() {
        if let selectedReport {
            reportStore.dismiss(selectedReport)
        }
        selectedReport = nil
        overlayEpoch += 1
    }

    func dismissTripSummary() {
        tripSummary = nil
        selectedPlace = nil
    }

    func mapRegionDidChange(_ region: MKCoordinateRegion) {
        mapRegion = region
        if let coordinate = currentLocation?.coordinate {
            searchService.bias(to: coordinate)
        } else {
            searchService.updateRegion(region)
        }
        if settings.loadOSMCameras {
            Task { await refreshCameras(force: false) }
        }
    }

    func userDidPanMap() {
        if followMode != .free {
            followMode = .free
        }
    }

    func refreshAlternatives() {
        Task { await checkFasterRoutes(force: true) }
    }

    func acceptFasterRoute() {
        guard let offer = fasterRouteOffer else { return }
        applyNavigationRoute(offer.route, announce: true)
        if let index = routes.firstIndex(where: { abs($0.route.expectedTravelTime - offer.route.expectedTravelTime) < 1 }) {
            selectedRouteIndex = routes[index].id
        }
        fasterRouteOffer = nil
        showAlternativesSheet = false
    }

    private func bind() {
        locationService.$location
            .receive(on: RunLoop.main)
            .sink { [weak self] location in
                self?.handleLocation(location)
            }
            .store(in: &cancellables)

        locationService.$heading
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.followMode == .heading, self.phase != .navigating || !self.overviewMode else { return }
                self.cameraEpoch += 1
            }
            .store(in: &cancellables)

        searchService.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        reportStore.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
                self?.overlayEpoch += 1
            }
            .store(in: &cancellables)
    }

    private func handleLocation(_ location: CLLocation?) {
        guard simulatedLocation == nil else { return }
        guard let location else { return }
        searchService.bias(to: location.coordinate)
        if followMode != .free {
            cameraEpoch += 1
        }
        if phase == .navigating {
            updateTrip(with: location)
            updateNavigationProgress(with: location)
        }
        evaluateProximity()
    }

    private func updateTrip(with location: CLLocation) {
        tripMaxSpeed = max(tripMaxSpeed, max(0, location.speed))
        if let lastTripLocation {
            let delta = location.distance(from: lastTripLocation)
            if delta < 80 {
                tripDistance += delta
            }
        }
        lastTripLocation = location
    }

    private func updateNavigationProgress(with location: CLLocation) {
        guard navigationRoute != nil else { return }
        updateRouteProgress(with: location)
        advanceStepIfNeeded(location: location)
        updateManeuver()
        announceManeuverIfNeeded()

        if remainingDistance < 35 {
            stopNavigation(arrived: true)
            return
        }

        evaluateOffRoute(location)
        if Date().timeIntervalSince(lastAlternativeCheckAt) > 50 {
            lastAlternativeCheckAt = Date()
            Task { await checkFasterRoutes(force: false) }
        }
    }

    private func updateRouteProgress(with location: CLLocation) {
        let snap = Geo.snap(location.coordinate, path: routePath, minimumIndex: snapIndex)
        snapIndex = max(snapIndex, snap.segmentIndex)
        remainingDistance = snap.remainingDistance
        if let route = navigationRoute, route.distance > 0 {
            remainingTime = max(0, route.expectedTravelTime * (snap.remainingDistance / route.distance))
        }
        let split = Geo.split(path: routePath, snap: snap)
        traveledPath = split.traveled
        remainingPath = split.remaining
        progressEpoch += 1
    }

    private func evaluateOffRoute(_ location: CLLocation) {
        guard !settings.simulationMode else { return }
        let accuracy = location.horizontalAccuracy
        if accuracy > 0, accuracy > 65 { return }
        let snap = Geo.snap(location.coordinate, path: routePath, minimumIndex: snapIndex)
        let threshold: CLLocationDistance = 48
        if snap.distanceFromRoute > threshold {
            if offRouteSince == nil {
                offRouteSince = Date()
            }
            let elapsed = Date().timeIntervalSince(offRouteSince ?? Date())
            if elapsed >= 1.6, Date().timeIntervalSince(lastRerouteAt) > 6 {
                lastRerouteAt = Date()
                offRouteSince = nil
                Task { await reroute(from: location.coordinate) }
            }
        } else if snap.distanceFromRoute < 28 {
            offRouteSince = nil
        }
    }

    private func reroute(from coordinate: CLLocationCoordinate2D) async {
        guard let place = selectedPlace else { return }
        isRerouting = true
        voiceService.speakClips(["rerouting"], fallbackText: "Ricalcolo il percorso più veloce.", interrupt: true)
        do {
            let destination = place.mapItem ?? MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
            destination.name = place.name
            let calculated = try await RouteService.calculate(
                from: coordinate,
                to: destination,
                avoidTolls: settings.avoidTolls,
                avoidHighways: settings.avoidHighways
            )
            routes = RouteService.labeledChoices(from: calculated)
            guard let preferred = RouteService.preferredRoute(from: calculated) else { return }
            selectedRouteIndex = routes.first(where: { abs($0.route.expectedTravelTime - preferred.expectedTravelTime) < 1 })?.id ?? 0
            applyNavigationRoute(preferred, announce: true)
        } catch {
            statusMessage = "Ricalcolo non riuscito. Continua sul percorso."
        }
        isRerouting = false
    }

    private func checkFasterRoutes(force: Bool) async {
        guard phase == .navigating, let place = selectedPlace, let location = currentLocation else { return }
        do {
            let destination = place.mapItem ?? MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
            destination.name = place.name
            let calculated = try await RouteService.calculate(
                from: location.coordinate,
                to: destination,
                avoidTolls: settings.avoidTolls,
                avoidHighways: settings.avoidHighways
            )
            let labeled = RouteService.labeledChoices(from: calculated)
            routes = labeled
            overlayEpoch += 1
            if let fastest = labeled.first, remainingTime - fastest.route.expectedTravelTime > 90 {
                fasterRouteOffer = fastest
                if force {
                    showAlternativesSheet = true
                } else {
                    statusMessage = "Trovato un percorso più veloce"
                }
            } else if force {
                showAlternativesSheet = true
            }
        } catch {
            if force {
                statusMessage = "Impossibile aggiornare i percorsi alternativi."
            }
        }
    }

    private func applyNavigationRoute(_ route: MKRoute, announce: Bool) {
        navigationRoute = route
        routePath = Geo.coordinates(of: route.polyline)
        stepPaths = route.steps.map { Geo.coordinates(of: $0.polyline) }
        currentStepIndex = min(1, max(0, route.steps.count - 1))
        snapIndex = 0
        announcedManeuverKeys = []
        remainingDistance = route.distance
        remainingTime = route.expectedTravelTime
        traveledPath = []
        remainingPath = routePath
        overlayEpoch += 1
        progressEpoch += 1
        updateManeuver()
        if announce {
            speakGuidance(start: true)
        }
        if let location = currentLocation {
            updateRouteProgress(with: location)
        }
        if settings.simulationMode, phase == .navigating {
            startSimulation()
        }
    }

    private func advanceStepIfNeeded(location: CLLocation) {
        guard currentStepIndex < stepPaths.count else { return }
        let path = stepPaths[currentStepIndex]
        guard let end = path.last else { return }
        if Geo.distance(location.coordinate, end) < 28, currentStepIndex < stepPaths.count - 1 {
            currentStepIndex += 1
        }
    }

    private func updateManeuver() {
        guard let route = navigationRoute else {
            maneuver = nil
            return
        }
        let steps = route.steps
        guard !steps.isEmpty else { return }
        let index = min(currentStepIndex, steps.count - 1)
        let step = steps[index]
        let next = index + 1 < steps.count ? steps[index + 1] : nil
        let distance: CLLocationDistance
        if let location = currentLocation, index < stepPaths.count, let end = stepPaths[index].last {
            distance = Geo.distance(location.coordinate, end)
        } else {
            distance = step.distance
        }
        maneuver = ManeuverState(
            instruction: ManeuverParser.italianInstruction(step.instructions),
            streetName: ManeuverParser.streetName(from: step),
            distanceMeters: distance,
            symbolName: ManeuverParser.symbolName(for: step.instructions),
            nextInstruction: next.map { ManeuverParser.italianInstruction($0.instructions) }
        )
    }

    private func speakGuidance(start: Bool) {
        guard settings.audioMode.allowsVoice, settings.voiceGuidanceEnabled, let maneuver else { return }
        if start {
            let clips = VoiceClipMapper.startClips(instruction: maneuver.instruction, distanceMeters: maneuver.distanceMeters)
            voiceService.speakClips(
                clips,
                fallbackText: "Tutto pronto, partiamo! \(spokenDistance(maneuver.distanceMeters)), \(maneuver.instruction)",
                interrupt: true
            )
        }
    }

    private func announceManeuverIfNeeded() {
        guard settings.audioMode.allowsVoice, settings.voiceGuidanceEnabled, let maneuver else { return }
        let thresholds: [CLLocationDistance] = [1000, 500, 200, 80]
        for threshold in thresholds where maneuver.distanceMeters <= threshold + 25 && maneuver.distanceMeters > threshold - 40 {
            let key = "\(currentStepIndex)-\(Int(threshold))"
            if !announcedManeuverKeys.contains(key) {
                announcedManeuverKeys.insert(key)
                let clips = VoiceClipMapper.maneuverClips(instruction: maneuver.instruction, distanceMeters: maneuver.distanceMeters)
                voiceService.speakClips(
                    clips,
                    fallbackText: "\(spokenDistance(maneuver.distanceMeters)), \(maneuver.instruction)"
                )
            }
        }
    }

    private func spokenDistance(_ meters: CLLocationDistance) -> String {
        if meters < 1000 {
            return "Tra \(Int((meters / 10).rounded() * 10)) metri"
        }
        let km = meters / 1000
        return String(format: "Tra %.1f chilometri", km).replacingOccurrences(of: ".", with: ",")
    }

    private func startSimulation() {
        simulationDistance = 0
        simulationTimer?.invalidate()
        let path = routePath
        let total = Geo.pathLength(path)
        let cruise = max(8.5, min(27.0, (navigationRoute?.distance ?? 1000) / max(navigationRoute?.expectedTravelTime ?? 60, 1)))
        simulationTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickSimulation(path: path, total: total, cruise: cruise)
            }
        }
    }

    private func tickSimulation(path: [CLLocationCoordinate2D], total: CLLocationDistance, cruise: CLLocationSpeed) {
        guard phase == .navigating else { return }
        simulationDistance += cruise * 0.5
        let sample = Geo.interpolate(path: path, distanceAlong: min(simulationDistance, total))
        simulatedHeading = sample.heading
        let location = CLLocation(
            coordinate: sample.coordinate,
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            course: sample.heading,
            speed: cruise,
            timestamp: Date()
        )
        simulatedLocation = location
        updateTrip(with: location)
        updateNavigationProgress(with: location)
        evaluateProximity()
        cameraEpoch += 1
        objectWillChange.send()
        if simulationDistance >= total - 8 {
            stopNavigation(arrived: true)
        }
    }

    private func startProximityTimer() {
        proximityTimer?.invalidate()
        proximityTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateProximity()
            }
        }
    }

    private func evaluateProximity() {
        reportStore.prune()
        guard let location = currentLocation else { return }
        let alertDistance = CLLocationDistance(settings.alertDistanceMeters)
        var best: (id: String, title: String, subtitle: String, distance: CLLocationDistance, limit: Int?, symbol: String, spoken: String, clip: String)?

        if settings.loadOSMCameras {
            for camera in cameras {
                let distance = Geo.distance(location.coordinate, camera.coordinate)
                if distance <= alertDistance, Geo.isApproaching(user: location.coordinate, heading: currentHeading, target: camera.coordinate) {
                    let subtitle = camera.maxspeedKmh.map { "Limite \($0) km/h" } ?? "Controllo velocità"
                    let candidate = (camera.id, "Autovelox", subtitle, distance, camera.maxspeedKmh, "camera.fill", camera.maxspeedKmh.map { "Attenzione, autovelox tra \(Int(distance.rounded())) metri, limite \($0) chilometri orari." } ?? "Attenzione, autovelox tra \(Int(distance.rounded())) metri.", "alert_speedcam")
                    if best == nil || distance < best!.distance {
                        best = candidate
                    }
                }
            }
        }

        for report in reportStore.reports {
            let distance = Geo.distance(location.coordinate, report.coordinate)
            if distance <= alertDistance, Geo.isApproaching(user: location.coordinate, heading: currentHeading, target: report.coordinate) {
                let spoken = "\(report.kind.spokenAlert) tra \(Int(distance.rounded())) metri."
                let candidate = (report.id.uuidString, report.kind.title, Formatters.distance(distance), distance, report.maxspeedKmh, report.kind.symbolName, spoken, report.kind.voiceClipId)
                if best == nil || distance < best!.distance {
                    best = candidate
                }
            }
        }

        if let best {
            proximityAlert = ProximityAlert(
                id: best.id,
                title: best.title,
                subtitle: best.subtitle,
                distanceMeters: best.distance,
                speedLimitKmh: best.limit,
                symbolName: best.symbol,
                tintName: "orange"
            )
            if !spokenHazards.contains(best.id) {
                spokenHazards.insert(best.id)
                Haptics.warning()
                if settings.audioMode.allowsAlerts {
                    voiceService.playAlertSound()
                    if settings.audioMode != .muted {
                        voiceService.speakClips([best.clip], fallbackText: best.spoken, interrupt: true)
                    }
                }
            }
        } else {
            if let current = proximityAlert, current.distanceMeters > alertDistance * 1.35 {
                spokenHazards.remove(current.id)
            }
            proximityAlert = nil
            spokenHazards = spokenHazards.filter { id in
                cameras.contains(where: { $0.id == id && Geo.distance(location.coordinate, $0.coordinate) < alertDistance * 1.5 })
                    || reportStore.reports.contains(where: { $0.id.uuidString == id && Geo.distance(location.coordinate, $0.coordinate) < alertDistance * 1.5 })
            }
        }
    }

    private func refreshCameras(force: Bool) async {
        guard settings.loadOSMCameras else { return }
        let fetched = await cameraService.fetchIfNeeded(around: mapRegion, force: force)
        cameras = fetched
        overlayEpoch += 1
    }

    private func nearbyCameraPlaces() -> [PlaceSelection] {
        let origin = currentLocation?.coordinate ?? mapRegion.center
        return cameras
            .map { camera in
                (
                    PlaceSelection(
                        name: camera.maxspeedKmh.map { "Autovelox · \($0) km/h" } ?? "Autovelox",
                        subtitle: "Controllo velocità",
                        coordinate: camera.coordinate
                    ),
                    Geo.distance(origin, camera.coordinate)
                )
            }
            .sorted { $0.1 < $1.1 }
            .prefix(20)
            .map(\.0)
    }

    func importVoicePack(from urls: [URL]) {
        do {
            let pack = try VoicePackStore.importPack(from: urls)
            updateSettings { settings in
                settings.customVoicePacks.removeAll { $0.id == pack.id }
                settings.customVoicePacks.append(pack)
                settings.voicePackId = pack.id
                settings.useSystemVoice = false
            }
            statusMessage = "Pacchetto voce importato: \(pack.name)"
            voiceService.preview(packId: pack.id)
        } catch {
            statusMessage = (error as? LocalizedError)?.errorDescription ?? "Importazione del pacchetto voce non riuscita."
        }
    }

    func deleteCustomVoicePack(_ pack: CustomVoicePack) {
        VoicePackStore.deleteCustomPack(pack)
        updateSettings { settings in
            settings.customVoicePacks.removeAll { $0.id == pack.id }
            if settings.voicePackId == pack.id {
                settings.voicePackId = "isabella"
            }
        }
    }

    private func rememberRecent(_ place: PlaceSelection) {
        recents.removeAll { Geo.distance($0.coordinate, place.coordinate) < 30 }
        recents.insert(
            SavedPlace(name: place.name, subtitle: place.subtitle, coordinate: place.coordinate, kind: .custom),
            at: 0
        )
        if recents.count > 12 {
            recents = Array(recents.prefix(12))
        }
        Persistence.saveRecents(recents)
    }
}
