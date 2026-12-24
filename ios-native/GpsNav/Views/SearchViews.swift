import CoreLocation
import MapKit
import SwiftUI

struct SearchChrome: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Dove andiamo?", text: Binding(
                    get: { model.searchService.query },
                    set: { model.searchService.updateQuery($0) }
                ))
                .textInputAutocapitalization(.words)
                .disableAutocorrection(true)
                .onTapGesture { model.expandSearch() }

                if model.searchExpanded {
                    Button("Chiudi") { model.collapseSearch() }
                        .font(.subheadline.weight(.semibold))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)

            if !model.searchExpanded {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        FavoriteChip(title: "Casa", symbol: "house.fill") { model.openFavorite(.home) }
                        FavoriteChip(title: "Lavoro", symbol: "briefcase.fill") { model.openFavorite(.work) }
                        ForEach(SearchCategory.allCases) { category in
                            FavoriteChip(title: category.title, symbol: category.symbolName) {
                                model.searchCategory(category)
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                }
            } else {
                SearchResultsPanel()
            }
        }
        .padding(.horizontal, 14)
    }
}

struct FavoriteChip: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct SearchResultsPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.searchService.isSearching {
                ProgressView("Ricerca in corso…")
                    .padding()
            }

            if !model.categoryResults.isEmpty {
                ForEach(model.categoryResults) { place in
                    Button {
                        model.present(place)
                    } label: {
                        PlaceRow(title: place.name, subtitle: place.subtitle, symbol: "mappin.circle.fill")
                    }
                    Divider()
                }
            } else if !model.searchService.suggestions.isEmpty {
                ForEach(model.searchService.suggestions) { suggestion in
                    Button {
                        model.selectSuggestion(suggestion)
                    } label: {
                        PlaceRow(title: suggestion.title, subtitle: suggestion.subtitle, symbol: "magnifyingglass")
                    }
                    Divider()
                }
            } else {
                if !model.favorites.isEmpty {
                    Text("Preferiti")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                    ForEach(model.favorites) { place in
                        Button {
                            model.present(PlaceSelection(saved: place))
                        } label: {
                            PlaceRow(
                                title: place.name,
                                subtitle: place.subtitle,
                                symbol: place.kind == .home ? "house.fill" : place.kind == .work ? "briefcase.fill" : "star.fill"
                            )
                        }
                    }
                }
                if !model.recents.isEmpty {
                    Text("Recenti")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                    ForEach(model.recents) { place in
                        Button {
                            model.present(PlaceSelection(saved: place))
                        } label: {
                            PlaceRow(title: place.name, subtitle: place.subtitle, symbol: "clock.fill")
                        }
                    }
                }
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .frame(maxHeight: 360)
    }
}

struct PlaceRow: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.blue)
                .frame(width: 24)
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
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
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
                    Label(Formatters.distance(location.distance(from: CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude))), systemImage: "location.fill")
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
