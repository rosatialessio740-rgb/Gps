import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            MapView(model: model)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                if model.phase != .navigating {
                    SearchChrome()
                } else if let maneuver = model.maneuver {
                    ManeuverBanner(maneuver: maneuver)
                }

                if let alert = model.proximityAlert {
                    ProximityAlertCard(alert: alert)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer()

                HStack(alignment: .bottom) {
                    SpeedometerView(
                        speed: model.settings.speedUnit.displaySpeed(fromMetersPerSecond: model.currentSpeedMps),
                        unit: model.settings.speedUnit.title,
                        limit: model.nearbySpeedLimit.map { model.settings.speedUnit.displayLimit($0) },
                        overLimit: model.isOverSpeedLimit
                    )
                    Spacer()
                    VStack(spacing: 12) {
                        RoundMapButton(symbol: "exclamationmark.bubble.fill", tint: .orange, label: "Segnala") {
                            model.showReportPicker = true
                        }
                        RoundMapButton(symbol: model.followMode.symbolName, tint: .blue, label: model.followMode.accessibilityLabel) {
                            if model.followMode == .free {
                                model.recenter()
                            } else {
                                model.cycleFollowMode()
                            }
                        }
                        Menu {
                            ForEach(MapStyleOption.allCases) { style in
                                Button(style.title) {
                                    model.updateSettings { $0.mapStyle = style }
                                }
                            }
                            Divider()
                            ForEach(AppearanceOverride.allCases) { appearance in
                                Button(appearance.title) {
                                    model.updateSettings { $0.appearance = appearance }
                                }
                            }
                        } label: {
                            Image(systemName: "square.3.layers.3d")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 48, height: 48)
                                .background(Color.indigo.gradient, in: Circle())
                                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                        }
                        .accessibilityLabel("Stile mappa")
                        RoundMapButton(symbol: "gearshape.fill", tint: .gray, label: "Impostazioni") {
                            model.showSettings = true
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, model.phase == .browsing ? 12 : 8)

                if model.phase == .routePreview {
                    RoutePreviewCard()
                } else if model.phase == .navigating {
                    NavigationCard()
                }
            }
            .padding(.top, 8)
            .animation(.spring(response: 0.35, dampingFraction: 0.86), value: model.proximityAlert?.id)
        }
        .sheet(isPresented: $model.showPlaceSheet) {
            if let place = model.selectedPlace {
                PlaceDetailSheet(place: place)
                    .presentationDetents([.medium, .large])
            }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $model.showReportPicker) {
            ReportPickerSheet()
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $model.selectedReport) { report in
            ReportDetailSheet(report: report)
                .presentationDetents([.height(280)])
        }
        .sheet(item: Binding(
            get: { model.tripSummary.map(TripSummaryItem.init) },
            set: { if $0 == nil { model.dismissTripSummary() } }
        )) { item in
            TripSummarySheet(summary: item.summary)
                .presentationDetents([.medium])
        }
        .overlay(alignment: .top) {
            if let message = model.statusMessage {
                Text(message)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 64)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                            if model.statusMessage == message {
                                model.statusMessage = nil
                            }
                        }
                    }
            }
        }
    }
}

private struct TripSummaryItem: Identifiable {
    var id: String { summary.destinationName + String(summary.duration) }
    var summary: TripSummary
}

struct RoundMapButton: View {
    let symbol: String
    let tint: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(tint.gradient, in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        }
        .accessibilityLabel(label)
    }
}
