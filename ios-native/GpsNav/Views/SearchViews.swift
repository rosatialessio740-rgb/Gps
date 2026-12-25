import CoreLocation
import MapKit
import SwiftUI

struct SearchChrome: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 10) {
            searchField
            if model.searchExpanded {
                shortcutRow
                SearchResultsPanel()
            } else if model.phase == .browsing {
                shortcutRow
            }
        }
        .padding(.horizontal, 14)
        .keyboardDoneToolbar()
        .onChange(of: model.searchExpanded) { _, expanded in
            if expanded {
                searchFocused = true
            } else {
                searchFocused = false
                Keyboard.dismiss()
            }
        }
        .onChange(of: searchFocused) { _, focused in
            if focused {
                model.expandSearch()
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Dove andiamo?", text: Binding(
                get: { model.searchService.query },
                set: { text in
                    model.searchService.updateQuery(text)
                    if !model.searchExpanded {
                        model.expandSearch()
                    }
                }
            ))
            .focused($searchFocused)
            .textInputAutocapitalization(.words)
            .disableAutocorrection(true)
            .submitLabel(.search)
            .onSubmit {
                model.submitSearch()
                searchFocused = false
                Keyboard.dismiss()
            }

            if !model.searchService.query.isEmpty {
                Button {
                    Keyboard.dismiss()
                    model.searchService.updateQuery("")
                    model.categoryResults = []
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancella")
            }

            if model.searchExpanded || searchFocused {
                Button("Fine") {
                    searchFocused = false
                    Keyboard.dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.plain)

                Button("Annulla") {
                    searchFocused = false
                    model.collapseSearch()
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
    }

    private var shortcutRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FavoriteChip(title: "Casa", symbol: "house.fill", tint: .indigo) {
                    Keyboard.dismiss()
                    model.openFavorite(.home)
                }
                FavoriteChip(title: "Lavoro", symbol: "briefcase.fill", tint: .teal) {
                    Keyboard.dismiss()
                    model.openFavorite(.work)
                }
                ForEach(SearchCategory.allCases) { category in
                    FavoriteChip(title: category.title, symbol: category.symbolName, tint: category.tint) {
                        model.searchCategory(category)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

struct FavoriteChip: View {
    let title: String
    let symbol: String
    var tint: Color = .blue
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.7))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct SearchResultsPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if model.searchService.isSearching {
                    HStack {
                        ProgressView()
                        Text("Ricerca in corso…")
                    }
                    .padding()
                }

                if let error = model.searchService.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                        .padding()
                }

                if !model.categoryResults.isEmpty {
                    ForEach(model.categoryResults) { place in
                        resultRow(place: place, symbol: "mappin.circle.fill")
                    }
                } else if !model.searchService.suggestions.isEmpty {
                    ForEach(model.searchService.suggestions) { suggestion in
                        Button {
                            model.selectSuggestion(suggestion)
                        } label: {
                            PlaceRow(
                                title: suggestion.title,
                                subtitle: suggestion.subtitle,
                                symbol: suggestion.symbolName,
                                distance: nil,
                                eta: nil
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 50)
                    }
                } else if model.searchService.query.isEmpty {
                    savedPlaces
                } else if !model.searchService.isSearching {
                    Text(model.searchService.emptyMessage ?? "Nessun risultato. Premi Cerca sulla tastiera.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding()
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxHeight: 360)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 0.8)
        )
    }

    @ViewBuilder
    private var savedPlaces: some View {
        if model.favorites.isEmpty && model.recents.isEmpty {
            Text("Cerca un indirizzo, una città o un luogo. I preferiti e i recenti compariranno qui.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding()
        }
        if !model.favorites.isEmpty {
            sectionTitle("Preferiti")
            ForEach(model.favorites) { place in
                savedRow(place, symbol: place.kind == .home ? "house.fill" : place.kind == .work ? "briefcase.fill" : "star.fill") {
                    Keyboard.dismiss()
                    model.removeFavorite(place)
                }
            }
        }
        if !model.recents.isEmpty {
            sectionTitle("Recenti")
            ForEach(model.recents) { place in
                savedRow(place, symbol: "clock.fill") {
                    Keyboard.dismiss()
                    model.removeRecent(place)
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 12)
    }

    private func savedRow(_ place: SavedPlace, symbol: String, onDelete: @escaping () -> Void) -> some View {
        resultRow(place: PlaceSelection(saved: place), symbol: symbol, onDelete: onDelete)
    }

    private func resultRow(place: PlaceSelection, symbol: String, onDelete: (() -> Void)? = nil) -> some View {
        HStack(spacing: 4) {
            Button {
                model.present(place)
            } label: {
                PlaceRow(
                    title: place.name,
                    subtitle: place.subtitle,
                    symbol: symbol,
                    distance: distanceText(for: place.coordinate),
                    eta: etaText(for: place.coordinate)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button("Vai") {
                model.navigateDirectly(to: place)
            }
            .font(.caption.weight(.bold))
            .buttonStyle(.borderedProminent)
            .padding(.trailing, onDelete == nil ? 10 : 4)

            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 8)
                .accessibilityLabel("Rimuovi")
            }
        }
    }

    private func distanceMeters(for coordinate: CLLocationCoordinate2D) -> CLLocationDistance? {
        guard let location = model.currentLocation else { return nil }
        return location.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }

    private func distanceText(for coordinate: CLLocationCoordinate2D) -> String? {
        distanceMeters(for: coordinate).map(Formatters.distance)
    }

    private func etaText(for coordinate: CLLocationCoordinate2D) -> String? {
        distanceMeters(for: coordinate).map(Formatters.estimatedDriveTime)
    }
}

struct PlaceRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    var distance: String?
    var eta: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.blue)
                .frame(width: 28, height: 28)
                .background(Color.blue.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let distance {
                    Text(distance)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                if let eta {
                    Text(eta)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.blue)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

struct PlaceDetailSheet: View {
    @EnvironmentObject private var model: AppModel
    let place: PlaceSelection

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(place.name)
                        .font(.title2.bold())
                    Text(place.subtitle)
                        .foregroundStyle(.secondary)

                    if let location = model.currentLocation {
                        let meters = location.distance(from: CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude))
                        HStack(spacing: 10) {
                            Label(Formatters.distance(meters), systemImage: "location.fill")
                            Label(Formatters.estimatedDriveTime(for: meters), systemImage: "clock.fill")
                        }
                        .font(.subheadline.weight(.semibold))
                    }

                    HStack {
                        Button {
                            model.toggleFavorite(place)
                        } label: {
                            Label(model.isFavorite(place) ? "Preferito" : "Salva", systemImage: model.isFavorite(place) ? "star.fill" : "star")
                        }
                        .buttonStyle(.bordered)

                        Button("Casa") { model.saveSpecialFavorite(place, kind: .home) }
                            .buttonStyle(.bordered)
                        Button("Lavoro") { model.saveSpecialFavorite(place, kind: .work) }
                            .buttonStyle(.bordered)
                    }

                    HStack(spacing: 10) {
                        Button {
                            model.requestDirections(to: place)
                        } label: {
                            Text("Indicazioni")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            model.navigateDirectly(to: place)
                        } label: {
                            Text("Vai")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Luogo")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneToolbar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") {
                        Keyboard.dismiss()
                        model.showPlaceSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
