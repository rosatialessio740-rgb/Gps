import SwiftUI

struct ManeuverBanner: View {
    let maneuver: ManeuverState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Image(systemName: maneuver.symbolName)
                    .font(.system(size: 34, weight: .bold))
                    .frame(width: 52, height: 52)
                    .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(Formatters.distance(maneuver.distanceMeters))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text(maneuver.instruction)
                        .font(.headline)
                        .lineLimit(2)
                    if !maneuver.streetName.isEmpty, maneuver.streetName != maneuver.instruction {
                        Text(maneuver.streetName)
                            .font(.subheadline)
                            .opacity(0.9)
                    }
                }
                Spacer()
            }
            if let next = maneuver.nextInstruction, !next.isEmpty {
                Text("Poi… \(next)")
                    .font(.subheadline.weight(.semibold))
                    .opacity(0.9)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(
            LinearGradient(colors: [Color(red: 0.05, green: 0.38, blue: 0.86), Color(red: 0.03, green: 0.24, blue: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .padding(.horizontal, 14)
        .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
    }
}

struct NavigationCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Formatters.eta(after: model.remainingTime))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("Arrivo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Formatters.duration(model.remainingTime))
                        .font(.title3.bold())
                    Text(Formatters.distance(model.remainingDistance))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Button {
                    model.cycleAudioMode()
                } label: {
                    Label(model.settings.audioMode.title, systemImage: model.settings.audioMode.symbolName)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    model.toggleOverview()
                } label: {
                    Label(model.overviewMode ? "Riprendi" : "Panoramica", systemImage: "map")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    model.stopNavigation(arrived: false)
                } label: {
                    Text("Termina")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

struct RoutePreviewCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(model.selectedPlace?.name ?? "Percorso")
                    .font(.headline)
                Spacer()
                Button("Chiudi") {
                    model.phase = .browsing
                    model.routes = []
                    model.overviewMode = false
                    model.followMode = .follow
                    model.overlayEpoch += 1
                    model.cameraEpoch += 1
                }
            }

            Toggle("Evita pedaggi", isOn: Binding(
                get: { model.settings.avoidTolls },
                set: { value in
                    model.updateSettings { $0.avoidTolls = value }
                    if let place = model.selectedPlace {
                        Task { await model.calculateRoutes(to: place) }
                    }
                }
            ))
            Toggle("Evita autostrade", isOn: Binding(
                get: { model.settings.avoidHighways },
                set: { value in
                    model.updateSettings { $0.avoidHighways = value }
                    if let place = model.selectedPlace {
                        Task { await model.calculateRoutes(to: place) }
                    }
                }
            ))

            if model.isCalculatingRoute {
                ProgressView("Calcolo del percorso…")
            } else if let error = model.routeError {
                Text(error)
                    .foregroundStyle(.red)
            } else {
                ForEach(model.routes) { choice in
                    Button {
                        model.selectRoute(choice.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(choice.title)
                                    .font(.subheadline.weight(.semibold))
                                Text("\(choice.durationText) · \(choice.distanceText) · arrivo \(choice.etaText)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if choice.id == model.selectedRouteIndex {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.blue)
                            }
                        }
                        .padding(10)
                        .background(
                            (choice.id == model.selectedRouteIndex ? Color.blue.opacity(0.12) : Color.primary.opacity(0.04)),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                model.startNavigation()
            } label: {
                Text(model.settings.simulationMode ? "Avvia simulazione" : "Avvia")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.routes.isEmpty || model.isCalculatingRoute)
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

struct SpeedometerView: View {
    let speed: Int
    let unit: String
    let limit: Int?
    let overLimit: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
            Circle()
                .stroke(overLimit ? Color.red : Color.blue, lineWidth: 6)
            VStack(spacing: 0) {
                Text("\(speed)")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(overLimit ? .red : .primary)
                Text(unit)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let limit {
                    Text("\(limit)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(overLimit ? Color.red : Color.white, in: Capsule())
                        .foregroundStyle(overLimit ? .white : .black)
                }
            }
        }
        .frame(width: 92, height: 92)
        .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
        .accessibilityLabel("Velocità \(speed) \(unit)")
    }
}

struct ProximityAlertCard: View {
    let alert: ProximityAlert

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: alert.symbolName)
                .font(.title2.bold())
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.title)
                    .font(.headline)
                Text("\(Formatters.distance(alert.distanceMeters)) · \(alert.subtitle)")
                    .font(.subheadline)
            }
            Spacer()
            if let limit = alert.speedLimitKmh {
                Text("\(limit)")
                    .font(.title.bold())
                    .frame(width: 52, height: 52)
                    .background(Color.white, in: Circle())
                    .foregroundStyle(.black)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(Color.orange.gradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 14)
        .shadow(color: .orange.opacity(0.35), radius: 10, y: 4)
    }
}

struct TripSummarySheet: View {
    @EnvironmentObject private var model: AppModel
    let summary: TripSummary

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: summary.arrived ? "flag.checkered" : "stop.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(.blue)
            Text(summary.arrived ? "Sei arrivato" : "Viaggio terminato")
                .font(.title2.bold())
            Text(summary.destinationName)
                .foregroundStyle(.secondary)

            HStack {
                summaryTile("Distanza", Formatters.distance(summary.distanceMeters))
                summaryTile("Durata", Formatters.duration(summary.duration))
            }
            HStack {
                summaryTile("Vel. max", Formatters.speed(summary.maxSpeedMps, unit: model.settings.speedUnit))
                summaryTile("Vel. media", Formatters.speed(summary.averageSpeedMps, unit: model.settings.speedUnit))
            }

            Button("Chiudi") { model.dismissTripSummary() }
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
    }

    private func summaryTile(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
