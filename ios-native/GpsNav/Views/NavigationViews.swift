import SwiftUI

struct ManeuverBanner: View {
    let maneuver: ManeuverState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Image(systemName: maneuver.symbolName)
                    .font(.system(size: 34, weight: .bold))
                    .frame(width: 56, height: 56)
                    .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(Formatters.distance(maneuver.distanceMeters))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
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
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.12), in: Capsule())
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.42, blue: 0.46), Color(red: 0.07, green: 0.22, blue: 0.48)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .padding(.horizontal, 14)
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
    }
}

struct NavigationCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Formatters.eta(after: model.remainingTime))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("Arrivo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Formatters.duration(model.remainingTime))
                        .font(.title3.bold())
                        .monospacedDigit()
                    Text(Formatters.distance(model.remainingDistance))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                navButton(model.overviewMode ? "Riprendi" : "Panoramica", model.overviewMode ? "location.north.line.fill" : "map") {
                    model.toggleOverview()
                }
                navButton("Alternative", "arrow.triangle.branch") {
                    model.refreshAlternatives()
                }
                navButton(model.settings.audioMode == .muted ? "Muto" : "Audio", model.settings.audioMode.symbolName) {
                    model.cycleAudioMode()
                }
                navButton("Segnala", "exclamationmark.bubble.fill") {
                    model.showReportPicker = true
                }
            }

            Button(role: .destructive) {
                model.stopNavigation(arrived: false)
            } label: {
                Text("Termina")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(Color.white.opacity(0.2), lineWidth: 0.8)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private func navButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.headline)
                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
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
                    Keyboard.dismiss()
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
                                Text(choice.label)
                                    .font(.subheadline.weight(.semibold))
                                Text("\(choice.durationText) · \(choice.distanceText) · arrivo \(choice.etaText)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let delta = choice.deltaText {
                                    Text(delta)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.blue)
                                }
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
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(Color.white.opacity(0.2), lineWidth: 0.8)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

struct SpeedometerView: View {
    let speed: Int
    let unit: String
    let limit: Int?
    let overLimit: Bool
    var approachingCamera: Bool = false

    var body: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
            Circle()
                .stroke(ringColor, lineWidth: 6)
            VStack(spacing: 0) {
                Text("\(speed)")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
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

    private var ringColor: Color {
        if overLimit { return .red }
        if approachingCamera { return .orange }
        return .blue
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
                    .monospacedDigit()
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

            Button("Chiudi") {
                Keyboard.dismiss()
                model.dismissTripSummary()
            }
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

struct AlternativesSheet: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                if let offer = model.fasterRouteOffer {
                    Section("Più veloce ora") {
                        Button("Passa al percorso più veloce · \(offer.durationText)") {
                            model.acceptFasterRoute()
                        }
                    }
                }
                Section("Percorsi") {
                    ForEach(model.routes) { choice in
                        Button {
                            model.selectRoute(choice.id)
                            model.showAlternativesSheet = false
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(choice.label)
                                    .font(.headline)
                                Text("\(choice.durationText) · \(choice.distanceText) · \(choice.etaText)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let delta = choice.deltaText {
                                    Text(delta)
                                        .font(.caption2)
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Percorsi alternativi")
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") {
                        Keyboard.dismiss()
                        model.showAlternativesSheet = false
                    }
                }
            }
        }
    }
}
