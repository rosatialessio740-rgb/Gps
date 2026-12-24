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
                SearchResultsPanel()
            } else if model.phase == .browsing {
                shortcutRow
            }
        }
        .padding(.horizontal, 14)
        .onChange(of: model.searchExpanded) { _, expanded in
            searchFocused = expanded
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
            .onSubmit { model.submitSearch() }
            .onTapGesture { model.expandSearch() }

            if !model.searchService.query.isEmpty {
                Button {
                    model.searchService.updateQuery("")
                    model.categoryResults = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Cancella")
            }

            if model.searchExpanded {
                Button("Annulla") {
                    searchFocused = false
                    model.collapseSearch()
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
        .contentShape(Capsule())
        .onTapGesture {
            model.expandSearch()
            searchFocused = true
        }
    }

    private var shortcutRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FavoriteChip(title: "Casa", symbol: "house.fill", tint: .indigo) { model.openFavorite(.home) }
                FavoriteChip(title: "Lavoro", symbol: "briefcase.fill", tint: .teal) { model.openFavorite(.work) }
                ForEach(SearchCategory.allCases) { category in
                    FavoriteChip(title: category.title, symbol: category.symbolName, tint: category.tint) {
                        model.searchCategory(category)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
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
                        resultButton(place: place, symbol: "mappin.circle.fill")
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
                                distance: nil
                            )
                        }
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
        .frame(maxHeight: 390)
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
                    model.removeFavorite(place)
                }
            }
        }
        if !model.recents.isEmpty {
            sectionTitle("Recenti")
            ForEach(model.recents) { place in
                savedRow(place, symbol: "clock.fill") {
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
        HStack {
            Button {
                model.present(PlaceSelection(saved: place))
            } label: {
                PlaceRow(
                    title: place.name,
                    subtitle: place.subtitle,
                    symbol: symbol,
                    distance: distanceText(for: place.coordinate)
                )
            }
            Button {
                model.navigateDirectly(to: PlaceSelection(saved: place))
            } label: {
                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                    .foregroundStyle(.blue)
                    .padding(.trailing, 8)
            }
            .accessibilityLabel("Indicazioni")
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 12)
            }
            .accessibilityLabel("Rimuovi")
        }
    }

    private func resultButton(place: PlaceSelection, symbol: String) -> some View {
        Button {
            model.present(place)
        } label: {
            PlaceRow(
                title: place.name,
                subtitle: place.subtitle,
                symbol: symbol,
                distance: distanceText(for: place.coordinate)
            )
        }
    }

    private func distanceText(for coordinate: CLLocationCoordinate2D) -> String? {
        guard let location = model.currentLocation else { return nil }
        return Formatters.distance(location.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)))
    }
}

struct PlaceRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    var distance: String?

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
            if let distance {
                Text(distance)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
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
            VStack(alignment: .leading, spacing: 16) {
                Text(place.name)
                    .font(.title2.bold())
                Text(place.subtitle)
                    .foregroundStyle(.secondary)

                if let location = model.currentLocation {
                    Label(
                        Formatters.distance(location.distance(from: CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude))),
                        systemImage: "location.fill"
                    )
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

                Button {
                    model.requestDirections(to: place)
                } label: {
                    Text("Indicazioni")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)

                Spacer()
            }
            .padding(20)
            .navigationTitle("Luogo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { model.showPlaceSheet = false }
                }
            }
        }
    }
}
