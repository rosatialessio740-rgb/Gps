import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Navigazione") {
                    Picker("Unità di misura", selection: Binding(
                        get: { model.settings.speedUnit },
                        set: { value in model.updateSettings { $0.speedUnit = value } }
                    )) {
                        ForEach(SpeedUnit.allCases) { unit in
                            Text(unit.title).tag(unit)
                        }
                    }

                    Toggle("Guida vocale", isOn: Binding(
                        get: { model.settings.voiceGuidanceEnabled },
                        set: { value in
                            model.updateSettings {
                                $0.voiceGuidanceEnabled = value
                                $0.audioMode = value ? .voice : .alertsOnly
                            }
                        }
                    ))

                    Picker("Distanza preavviso autovelox", selection: Binding(
                        get: { model.settings.alertDistanceMeters },
                        set: { value in model.updateSettings { $0.alertDistanceMeters = value } }
                    )) {
                        ForEach(AppSettings.alertDistanceOptions, id: \.self) { meters in
                            Text("\(meters) m").tag(meters)
                        }
                    }

                    Toggle("Evita pedaggi", isOn: Binding(
                        get: { model.settings.avoidTolls },
                        set: { value in model.updateSettings { $0.avoidTolls = value } }
                    ))
                    Toggle("Evita autostrade", isOn: Binding(
                        get: { model.settings.avoidHighways },
                        set: { value in model.updateSettings { $0.avoidHighways = value } }
                    ))
                }

                Section("Voce di guida") {
                    Picker("Stile", selection: Binding(
                        get: { model.settings.voiceStyle },
                        set: { value in model.updateSettings { $0.voiceStyle = value } }
                    )) {
                        ForEach(VoiceStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }

                    Picker("Voce", selection: Binding(
                        get: { model.settings.voiceIdentifier ?? "" },
                        set: { value in
                            model.updateSettings { $0.voiceIdentifier = value.isEmpty ? nil : value }
                        }
                    )) {
                        Text("Auto (Migliore)").tag("")
                        ForEach(model.voiceService.italianVoices()) { voice in
                            Text("\(voice.name) · \(voice.qualityTitle)").tag(voice.id)
                        }
                    }

                    Button("Prova voce") {
                        model.voiceService.apply(settings: model.settings)
                        model.voiceService.preview()
                    }

                    if !model.voiceService.hasHighQualityItalianVoice() {
                        Text("Per una voce più calda e naturale, scarica Federica o Alice in Impostazioni > Accessibilità > Contenuto letto ad alta voce > Voci > Italiano, scegliendo Avanzata o Premium.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Mappa") {
                    Picker("Stile mappa", selection: Binding(
                        get: { model.settings.mapStyle },
                        set: { value in model.updateSettings { $0.mapStyle = value } }
                    )) {
                        ForEach(MapStyleOption.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    Picker("Aspetto", selection: Binding(
                        get: { model.settings.appearance },
                        set: { value in model.updateSettings { $0.appearance = value } }
                    )) {
                        ForEach(AppearanceOverride.allCases) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    }
                    Toggle("Carica autovelox OSM", isOn: Binding(
                        get: { model.settings.loadOSMCameras },
                        set: { value in model.updateSettings { $0.loadOSMCameras = value } }
                    ))
                }

                Section("Prova") {
                    Toggle("Modalità simulazione percorso", isOn: Binding(
                        get: { model.settings.simulationMode },
                        set: { value in model.updateSettings { $0.simulationMode = value } }
                    ))
                    Text("Quando è attiva, Avvia simula la guida lungo il percorso calcolato. Utile per provare indicazioni, voce, tachimetro e avvisi autovelox anche da fermi.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Informazioni") {
                    Text("GpsNav usa MapKit, Core Location e i dati pubblici OpenStreetMap per gli autovelox. Nessuna chiave API a pagamento è richiesta.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Impostazioni")
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fine") {
                        Keyboard.dismiss()
                        dismiss()
                    }
                }
            }
        }
    }
}

struct ReportPickerSheet: View {
    @EnvironmentObject private var model: AppModel

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    reportGroup("Autovelox", kinds: [.fixedCamera, .mobileCamera])
                    reportGroup("Controlli", kinds: [.police, .checkpoint])
                    reportGroup("Traffico", kinds: [.trafficModerate, .trafficHeavy, .trafficStopped])
                    reportGroup("Strada", kinds: [.accident, .roadworks, .obstacle, .pothole, .stalledVehicle])
                    reportGroup("Meteo", kinds: [.weather, .fog])
                }
                .padding()
            }
            .navigationTitle("Segnala")
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") {
                        Keyboard.dismiss()
                        model.showReportPicker = false
                    }
                }
            }
        }
    }

    private func reportGroup(_ title: String, kinds: [ReportKind]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(kinds) { kind in
                    Button {
                        Keyboard.dismiss()
                        model.submitReport(kind)
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: kind.symbolName)
                                .font(.title2)
                            Text(kind.title)
                                .font(.subheadline.weight(.semibold))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 84)
                        .foregroundStyle(.white)
                        .background(kind.tint.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
        }
    }
}

struct ReportDetailSheet: View {
    @EnvironmentObject private var model: AppModel
    let report: RoadReport

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: report.kind.symbolName)
                .font(.largeTitle)
                .foregroundStyle(report.kind.tint)
            Text(report.kind.title)
                .font(.title3.bold())
            Text("Segnalato \(report.confirmations) volt\(report.confirmations == 1 ? "a" : "e")")
                .foregroundStyle(.secondary)
            HStack {
                Button("Non c'è più") {
                    model.dismissSelectedReport()
                }
                .buttonStyle(.bordered)
                Button("Conferma") {
                    model.confirmSelectedReport()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
    }
}
