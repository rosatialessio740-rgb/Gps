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

                if model.isRerouting {
                    Text("Ricalcolo percorso…")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }

                if let alert = model.proximityAlert {
                    ProximityAlertCard(alert: alert)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let offer = model.fasterRouteOffer, model.phase == .navigating {
                    Button {
                        Keyboard.dismiss()
                        model.acceptFasterRoute()
                    } label: {
                        Text("Percorso più veloce · \(offer.durationText)")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.green.opacity(0.9), in: Capsule())
                            .foregroundStyle(.white)
                    }
                }

                Spacer(minLength: 0)
                    .allowsHitTesting(false)

                if !model.searchExpanded {
                    bottomChrome
                }

                if model.phase == .routePreview {
                    RoutePreviewCard()
                } else if model.phase == .navigating {
                    NavigationCard()
                }
            }
            .padding(.top, 8)
            .animation(.spring(response: 0.35, dampingFraction: 0.86), value: model.proximityAlert?.id)
        }
        .keyboardDoneToolbar()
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
        .sheet(isPresented: $model.showAlternativesSheet) {
            AlternativesSheet()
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

    private var bottomChrome: some View {
        HStack(alignment: .bottom) {
            if model.phase != .routePreview {
                SpeedometerView(
                    speed: model.settings.speedUnit.displaySpeed(fromMetersPerSecond: model.currentSpeedMps),
                    unit: model.settings.speedUnit.title,
                    limit: model.nearbySpeedLimit.map { model.settings.speedUnit.displayLimit($0) },
                    overLimit: model.isOverSpeedLimit,
                    approachingCamera: model.proximityAlert?.speedLimitKmh != nil
                )
            }
            Spacer()
            if model.phase != .navigating {
                VStack(spacing: 12) {
                    RoundMapButton(symbol: model.followMode.symbolName, tint: .blue, label: model.followMode.accessibilityLabel) {
                        Keyboard.dismiss()
                        if model.followMode == .free {
                            model.recenter()
                        } else {
                            model.cycleFollowMode()
                        }
                    }
                    RoundMapButton(
                        symbol: model.followMode == .heading ? "view.3d" : "view.2d",
                        tint: .indigo,
                        label: "Camera 2D o 3D"
                    ) {
                        Keyboard.dismiss()
                        model.followMode = model.followMode == .heading ? .follow : .heading
                        model.cameraEpoch += 1
                    }
                    Menu {
                        ForEach(MapStyleOption.allCases) { style in
                            Button(style.title) {
                                Keyboard.dismiss()
                                model.updateSettings { $0.mapStyle = style }
                            }
                        }
                        Divider()
                        ForEach(AppearanceOverride.allCases) { appearance in
                            Button(appearance.title) {
                                Keyboard.dismiss()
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
                        Keyboard.dismiss()
                        model.showSettings = true
                    }
                    Button {
                        Keyboard.dismiss()
                        model.showReportPicker = true
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "exclamationmark.bubble.fill")
                                .font(.title2.bold())
                            Text("Segnala")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(Color.orange.gradient, in: Circle())
                        .shadow(color: .orange.opacity(0.35), radius: 10, y: 4)
                    }
                    .accessibilityLabel("Segnala")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, model.phase == .browsing ? 12 : 8)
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
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
