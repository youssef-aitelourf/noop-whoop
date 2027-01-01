import NoopCore
import SwiftUI

/// Search field, the three lists, and the way to the food sheet.
struct FoodSearchList: View {
    /// What the scanner ends on.
    enum Scanned {
        case found(Food)
        case unknown(String)
    }

    let meal: Meal?
    let date: String
    let close: () -> Void
    private let scan: Scanned?

    private enum Tab: Hashable {
        case all, recent, favorites
    }

    private struct SearchKey: Equatable {
        let text: String
        let isShown: Bool
        let attempt: Int
    }

    private struct Picked: Hashable {
        let food: Food
        let serving: RecentFood?
        let meal: Meal

        static func == (left: Picked, right: Picked) -> Bool { left.food.id == right.food.id }
        func hash(into hasher: inout Hasher) { hasher.combine(food.id) }
    }

    private struct NewProduct: Hashable {
        let id = UUID()
        let barcode: String?
    }

    @Environment(AppState.self) private var appState

    @State private var query = ""
    @State private var tab = Tab.all
    @State private var results: [Food] = []
    /// What `results` answers, nil before the first answer.
    @State private var answered: String?
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchAttempt = 0
    @State private var recents: [RecentFood]?
    @State private var recentsError: String?
    @State private var favoritesLoaded = false
    @State private var favoritesError: String?
    @State private var listAttempt = 0
    @State private var picked: Picked?
    @State private var hasFocused = false
    @State private var isScanning = false
    /// Acted on once the scanner has closed.
    @State private var scanned: Scanned?
    @State private var newProduct: NewProduct?
    /// `scan` is still to be opened.
    @State private var isOpeningScan: Bool
    @FocusState private var isTyping: Bool

    init(meal: Meal?, date: String, scan: Scanned?, close: @escaping () -> Void) {
        self.meal = meal
        self.date = date
        self.scan = scan
        self.close = close
        _isOpeningScan = State(initialValue: scan != nil)
    }

    private var nutrition: NutritionStore { appState.nutrition }

    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isSearch: Bool { tab == .all && text.count >= 2 }

    var body: some View {
        VStack(spacing: 0) {
            if !nutrition.isConnected {
                note("Connecte-toi à ton compte Vigie dans les réglages pour chercher un aliment.")
                    .padding(NoopTheme.Space.screen)
                Spacer()
            } else if nutrition.needsPassword {
                note("Ta session est terminée. Saisis ton mot de passe dans les réglages.")
                    .padding(NoopTheme.Space.screen)
                Spacer()
            } else if isOpeningScan {
                ScrollView {
                    FoodRowsSkeleton()
                        .padding(NoopTheme.Space.screen)
                }
            } else {
                controls
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                        switch tab {
                        case .all:
                            if isSearch { searchResults } else { beforeTyping }
                        case .recent:
                            recentList
                        case .favorites:
                            favoriteList
                        }
                    }
                    .padding(.horizontal, NoopTheme.Space.screen)
                    .padding(.bottom, NoopTheme.Space.m)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
        // On the page: the field is above the list.
        .noopKeyboard()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(meal.map { Text("Ajouter : \($0.title)") } ?? Text("Ajouter un aliment"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Fermer", action: close)
            }
        }
        .navigationDestination(item: $picked) { picked in
            FoodSheet(
                mode: .add(picked.food, serving: picked.serving, meal: picked.meal, date: date),
                onDone: close
            )
            .environment(\.foodDeleted, forget)
        }
        .navigationDestination(item: $newProduct) { product in
            ProductEditorView(
                barcode: product.barcode, meal: meal, date: date,
                close: close, onSaved: refresh, onDeleted: forget
            )
        }
        .fullScreenCover(isPresented: $isScanning, onDismiss: openScanned) {
            BarcodeScannerView(onFound: { scanned = .found($0) }, onCreate: { scanned = .unknown($0) })
        }
        .task(id: SearchKey(text: text, isShown: tab == .all, attempt: searchAttempt)) { await search() }
        .task(id: listAttempt) {
            await loadLists()
            // Only now: the food sheet starts from the last serving.
            guard isOpeningScan, !Task.isCancelled else { return }
            scanned = scan
            openScanned()
            isOpeningScan = false
        }
        .onAppear {
            // Only on opening: coming back from a food keeps the list in view.
            guard !hasFocused else { return }
            hasFocused = true
            isTyping = scan == nil
        }
    }

    private var controls: some View {
        VStack(spacing: NoopTheme.Space.s) {
            HStack(spacing: NoopTheme.Space.xs) {
                searchField
                Button {
                    isTyping = false
                    isScanning = true
                } label: {
                    Image(systemName: "barcode.viewfinder")
                }
                .buttonStyle(.noopIcon)
                .accessibilityLabel(Text("Scanner un code-barres"))
            }

            Picker("Liste", selection: $tab) {
                Text("Tous").tag(Tab.all)
                Text("Récents").tag(Tab.recent)
                Text("Favoris").tag(Tab.favorites)
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, NoopTheme.Space.screen)
        .padding(.vertical, NoopTheme.Space.s)
    }

    private var searchField: some View {
        HStack(spacing: NoopTheme.Space.xxs) {
            TextField("Nom de l'aliment", text: $query)
                .accessibilityLabel("Nom de l'aliment")
                .focused($isTyping)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .foregroundStyle(NoopTheme.textPrimary)
            if !query.isEmpty {
                Button {
                    query = ""
                    isTyping = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(NoopTheme.textSecondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        // The field already has its height.
                        .padding(.vertical, -NoopTheme.Space.xs)
                }
                .accessibilityLabel(Text("Effacer la recherche"))
            }
        }
        .noopField(isFocused: isTyping, fill: NoopTheme.card)
    }

    // MARK: Products

    private var createRow: some View {
        Button("Créer un produit") {
            isTyping = false
            newProduct = NewProduct(barcode: nil)
        }
        .buttonStyle(.noopSecondary)
    }

    private func openScanned() {
        switch scanned {
        case let .found(food):
            let last = recents?.first { $0.id == food.id }
            picked = Picked(food: food, serving: last, meal: meal ?? Meal.suggested(at: Date()))
        case let .unknown(barcode):
            newProduct = NewProduct(barcode: barcode)
        case nil:
            break
        }
        scanned = nil
    }

    /// The results no longer match the user's products: they are asked again.
    private func refresh() {
        results = []
        answered = nil
    }

    private func forget(_ foodId: String) {
        picked = nil
        newProduct = nil
        recents?.removeAll { $0.id == foodId }
        refresh()
        searchAttempt += 1
    }

    // MARK: Lists

    @ViewBuilder
    private var searchResults: some View {
        if let searchError {
            failure(searchError) { searchAttempt += 1 }
        } else if results.isEmpty, isSearching || answered == nil {
            FoodRowsSkeleton()
        }
        if results.isEmpty, answered != nil, searchError == nil, !isSearching {
            empty("magnifyingglass", "Aucun aliment trouvé. Essaie un nom plus court.")
        }
        card(results)
        if answered != nil, searchError == nil, !isSearching {
            createRow
        }
    }

    @ViewBuilder
    private var beforeTyping: some View {
        note("Tape au moins 2 lettres pour chercher dans tous les aliments.")
        recentRows(filter: "")
    }

    @ViewBuilder
    private var recentList: some View {
        recentRows(filter: text)
    }

    @ViewBuilder
    private func recentRows(filter: String) -> some View {
        if let recentsError {
            failure(recentsError) { listAttempt += 1 }
        }
        if let recents {
            let shown = recents.filter { Self.matches($0.food, filter) }
            if recents.isEmpty {
                empty("clock", "Les aliments que tu ajoutes apparaîtront ici.")
            } else if shown.isEmpty {
                empty("magnifyingglass", "Aucun aliment récent ne correspond.")
            }
            card(shown.map(\.food))
        } else if recentsError == nil {
            FoodRowsSkeleton()
        }
    }

    @ViewBuilder
    private var favoriteList: some View {
        if let favoritesError {
            failure(favoritesError) { listAttempt += 1 }
        }
        let shown = nutrition.favorites.filter { Self.matches($0, text) }
        if !shown.isEmpty {
            card(shown)
        } else if !nutrition.favorites.isEmpty {
            empty("magnifyingglass", "Aucun favori ne correspond.")
        } else if favoritesLoaded {
            empty("star", "Touche l'étoile d'un aliment pour le retrouver ici.")
        } else if favoritesError == nil {
            FoodRowsSkeleton()
        }
    }

    private func empty(_ symbol: String, _ message: LocalizedStringKey) -> some View {
        EmptyStateView(symbol: symbol, message: message)
            .padding(.vertical, NoopTheme.Space.l)
    }

    /// The foods as rows of one card.
    @ViewBuilder
    private func card(_ foods: [Food]) -> some View {
        if !foods.isEmpty {
            LazyVStack(spacing: 0) {
                ForEach(foods) { food in
                    row(food)
                    if food.id != foods.last?.id { Hairline() }
                }
            }
            .padding(.horizontal, NoopTheme.Space.m)
            .noopCard(padding: 0)
        }
    }

    private func row(_ food: Food) -> some View {
        let last = recents?.first { $0.id == food.id }
        return Button {
            isTyping = false
            picked = Picked(food: food, serving: last, meal: meal ?? Meal.suggested(at: Date()))
        } label: {
            FoodRow(food: food, last: last)
        }
        .buttonStyle(.pressable)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func failure(_ message: String, retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text(verbatim: message)
                .font(.footnote)
                .foregroundStyle(NoopTheme.recoveryYellow)
            SettingsButton(title: "Réessayer", action: retry)
        }
    }

    // MARK: Requests

    /// Run again at each key: the previous run is cancelled, so its late answer is dropped.
    private func search() async {
        let text = text
        guard tab == .all else { return }
        guard text.count >= 2 else {
            results = []
            answered = nil
            searchError = nil
            isSearching = false
            return
        }
        guard text != answered else {
            searchError = nil
            isSearching = false
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(300))
            searchError = nil
            isSearching = true
            let found = try await nutrition.search(text)
            try Task.checkCancellation()
            results = found
            answered = text
            isSearching = false
        } catch {
            guard !Task.isCancelled else { return }
            isSearching = false
            if !(error is CancellationError) { searchError = error.localizedDescription }
        }
    }

    private func loadLists() async {
        guard nutrition.isConnected, !nutrition.needsPassword else { return }
        recentsError = nil
        favoritesError = nil
        async let favorites: Void = loadFavorites()
        do {
            recents = try await nutrition.recentFoods()
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { recentsError = error.localizedDescription }
        }
        await favorites
    }

    private func loadFavorites() async {
        do {
            try await nutrition.loadFavorites()
            favoritesLoaded = true
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { favoritesError = error.localizedDescription }
        }
    }

    /// Ignores case and accents.
    private static func matches(_ food: Food, _ filter: String) -> Bool {
        func plain(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: AppLocale.current)
                .replacingOccurrences(of: "œ", with: "oe")
        }
        return filter.isEmpty || plain("\(food.name) \(food.brand ?? "")").contains(plain(filter))
    }
}
