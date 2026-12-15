import NoopCore
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppState.self) private var appState

    @State private var draftAiProvider: AiProvider = .auto
    @State private var draftAiKey = ""
    @State private var draftAiModel = ""
    @State private var showAiKey = false

    @State private var draftWhoopClientId = ""
    @State private var draftWhoopClientSecret = ""
    @State private var draftWhoopRedirectUri = ""
    @State private var showWhoopSecret = false
    @State private var whoopCloudExpanded = false

    @State private var copiedRedirectURI = false
    @State private var copiedSideStoreURL = false

    private static let sideStoreSourceURL =
        "https://github.com/youssef-aitelourf/noop-whoop/releases/download/latest/source.json"

    private var dataModeBinding: Binding<DataMode> {
        Binding(
            get: { appState.mode },
            set: { newMode in
                if newMode == .live, !appState.whoopConnected { return }
                appState.setDataMode(newMode)
            }
        )
    }

    private var aiKeyPlaceholder: String {
        "AIza... / sk-or-v1-... / sk-ant-... / sk-..."
    }

    private var aiModelPlaceholder: String {
        draftAiProvider == .openrouter
            ? "Ex. google/gemini-2.5-pro (optionnel)"
            : "Modèle personnalisé (optionnel)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    strapDirectSection
                    dataSourceSection
                    aiCoachSection
                    whoopCloudSection
                    sideStoreSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 20)
            }
            .background(NoopTheme.background)
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.large)
        }
        .onAppear(perform: syncDraftFieldsFromAppState)
    }

    // MARK: - Section 1 — BLE direct

    private var strapDirectSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Connexion Directe WHOOP 4.0 (Bluetooth · Sans abonnement)")
            StrapConnectionCard()
        }
    }

    // MARK: - Section 2 — Data source

    private var dataSourceSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Source de Données & Simulateur")

            VStack(alignment: .leading, spacing: 10) {
                Picker("Source", selection: dataModeBinding) {
                    Text("Bluetooth 4.0").tag(DataMode.bluetooth)
                    Text("Synthétique").tag(DataMode.synthetic)
                    Text("API Cloud").tag(DataMode.live)
                }
                .pickerStyle(.segmented)

                if appState.mode == .live, !appState.whoopConnected {
                    Text("Connectez l'API Cloud WHOOP v2 ci-dessous (abonnement requis).")
                        .font(.caption)
                        .foregroundStyle(NoopTheme.textMuted)
                }

                sqliteStorageBar
            }
            .noopCard(padding: 16)

            if appState.mode != .synthetic {
                Text("Scénarios synthétiques — utiles pour explorer l'interface sans bracelet.")
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textMuted)
            }

            VStack(spacing: 10) {
                ForEach(SyntheticScenario.allCases) { scenario in
                    scenarioCard(scenario)
                }
            }
            .opacity(appState.mode == .synthetic ? 1 : 0.88)

            Button {
                appState.switchScenario(appState.scenario, regenerate: true)
            } label: {
                Text("Régénérer 30 jours")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .tint(NoopTheme.strainCyan)
        }
    }

    private var sqliteStorageBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "cylinder.split.1x2")
                .font(.caption.weight(.semibold))
                .foregroundStyle(NoopTheme.strainCyan)
            Text(
                "\(appState.strapStatus.totalStoredSamples) échantillons BLE · \(appState.coachMemory.count) faits mémoire Coach"
            )
            .font(.caption2.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(NoopTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(NoopTheme.background.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func scenarioCard(_ scenario: SyntheticScenario) -> some View {
        let isActive = appState.scenario == scenario
        return Button {
            appState.switchScenario(scenario, regenerate: false)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(scenario.titleFr)
                    .font(.headline)
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(scenario.subtitleFr)
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard(padding: 14)
            .overlay {
                if isActive {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(NoopTheme.strainCyan, lineWidth: 2)
                        .shadow(color: NoopTheme.strainCyan.opacity(0.35), radius: 8)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Section 3 — AI Coach

    private var aiCoachSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Clé API Coach IA (Keychain iOS)")

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    statusPill(
                        label: appState.aiHasKey ? "Clé enregistrée" : "Aucune clé",
                        color: appState.aiHasKey ? NoopTheme.recoveryGreen : NoopTheme.textMuted
                    )
                    if let preview = appState.aiKeyPreview, appState.aiHasKey {
                        Text(preview)
                            .font(.caption.monospaced())
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                    if let detected = appState.aiDetectedProvider, appState.aiHasKey {
                        Text(detected.displayName)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(NoopTheme.sleepLavender)
                    }
                }

                Picker("Fournisseur", selection: $draftAiProvider) {
                    ForEach(AiProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }

                HStack {
                    Group {
                        if showAiKey {
                            TextField(aiKeyPlaceholder, text: $draftAiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField(aiKeyPlaceholder, text: $draftAiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    .font(.subheadline.monospaced())

                    Button {
                        showAiKey.toggle()
                    } label: {
                        Image(systemName: showAiKey ? "eye.slash" : "eye")
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                    .accessibilityLabel(showAiKey ? "Masquer la clé" : "Afficher la clé")
                }

                TextField(aiModelPlaceholder, text: $draftAiModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline)

                Button {
                    let key = draftAiKey.isEmpty ? nil : draftAiKey
                    appState.saveAiSettings(
                        provider: draftAiProvider,
                        apiKey: key,
                        model: draftAiModel,
                        clearKey: false
                    )
                    if !draftAiKey.isEmpty {
                        draftAiKey = ""
                    }
                } label: {
                    Text("Enregistrer dans le Keychain")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(NoopTheme.strainCyan)

                if appState.aiHasKey {
                    Button(role: .destructive) {
                        appState.saveAiSettings(
                            provider: draftAiProvider,
                            apiKey: nil,
                            model: draftAiModel,
                            clearKey: true
                        )
                        draftAiKey = ""
                    } label: {
                        Text("Supprimer la clé")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                }

                Text("Stockée uniquement dans le Keychain sécurisé de votre iPhone — jamais dans Git ni dans l'IPA.")
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textMuted)
            }
            .noopCard(padding: 16)
        }
    }

    // MARK: - Section 4 — WHOOP Cloud (collapsible)

    private var whoopCloudSection: some View {
        DisclosureGroup(
            isExpanded: $whoopCloudExpanded,
            content: {
                whoopCloudContent
                    .padding(.top, 8)
            },
            label: {
                Text("API Cloud WHOOP v2 (optionnel, abonnement requis)")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
            }
        )
    }

    private var whoopCloudContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            whoopChecklist

            labeledField("WHOOP Client ID") {
                TextField("Client ID", text: $draftWhoopClientId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            labeledField("WHOOP Client Secret") {
                HStack {
                    Group {
                        if showWhoopSecret {
                            TextField(
                                appState.whoopHasClientSecret
                                    ? "Déjà enregistré dans le Keychain"
                                    : "Client Secret",
                                text: $draftWhoopClientSecret
                            )
                        } else {
                            SecureField(
                                appState.whoopHasClientSecret
                                    ? "Déjà enregistré dans le Keychain"
                                    : "Client Secret",
                                text: $draftWhoopClientSecret
                            )
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    Button {
                        showWhoopSecret.toggle()
                    } label: {
                        Image(systemName: showWhoopSecret ? "eye.slash" : "eye")
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
            }

            labeledField("Redirect URI") {
                TextField("noop://callback", text: $draftWhoopRedirectUri)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline.monospaced())
            }

            Button {
                let secret = draftWhoopClientSecret.isEmpty ? nil : draftWhoopClientSecret
                appState.saveWhoopCredentials(
                    clientId: draftWhoopClientId,
                    clientSecret: secret,
                    redirectUri: draftWhoopRedirectUri
                )
                if !draftWhoopClientSecret.isEmpty {
                    draftWhoopClientSecret = ""
                }
            } label: {
                Text("Enregistrer les identifiants")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.bordered)
            .tint(NoopTheme.strainCyan)

            whoopActionBlock
        }
        .noopCard(padding: 16)
    }

    private var whoopChecklist: some View {
        VStack(alignment: .leading, spacing: 10) {
            checklistRow(
                number: 1,
                text: "Créer une app sur developer-dashboard.whoop.com"
            )

            VStack(alignment: .leading, spacing: 6) {
                checklistRow(
                    number: 2,
                    text: "Copier la Redirect URI dans le tableau de bord WHOOP"
                )
                HStack(spacing: 8) {
                    Text(appState.whoopRedirectUri)
                        .font(.caption.monospaced())
                        .foregroundStyle(NoopTheme.textSecondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button {
                        UIPasteboard.general.string = appState.whoopRedirectUri
                        copiedRedirectURI = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            copiedRedirectURI = false
                        }
                    } label: {
                        Label("Copier", systemImage: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                    }
                    if copiedRedirectURI {
                        Text("Copié !")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(NoopTheme.recoveryGreen)
                    }
                }
                .padding(10)
                .background(NoopTheme.cardElevated)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            checklistRow(
                number: 3,
                text: "Enregistrer Client ID et Client Secret (Keychain) ci-dessous"
            )

            checklistRow(
                number: 4,
                text: "Cliquer « Connecter mon WHOOP 4.0 » (connexion OAuth2)"
            )
        }
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private var whoopActionBlock: some View {
        if appState.whoopConnected {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(NoopTheme.recoveryGreen)
                        .frame(width: 8, height: 8)
                    Text("API Cloud WHOOP connectée")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NoopTheme.recoveryGreen)
                }

                if let synced = appState.whoopLastSyncedAt {
                    Text("Dernière synchro : \(synced.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(NoopTheme.textSecondary)
                }

                Button {
                    Task { await appState.syncWhoop() }
                } label: {
                    HStack {
                        if appState.isSyncingWhoop {
                            ProgressView()
                                .tint(NoopTheme.textPrimary)
                        }
                        Text("Synchroniser maintenant")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(NoopTheme.strainCyan)
                .disabled(appState.isSyncingWhoop)

                Button(role: .destructive) {
                    appState.disconnectWhoop()
                } label: {
                    Text("Déconnecter")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
        } else {
            Button {
                Task { await appState.connectWhoop() }
            } label: {
                Text("Connecter l'API Cloud WHOOP")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(NoopTheme.strainCyan)
            .disabled(
                appState.whoopClientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !appState.whoopHasClientSecret
            )
        }
    }

    // MARK: - Section 5 — SideStore

    private var sideStoreSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("SideStore & Mises à jour")

            VStack(alignment: .leading, spacing: 10) {
                Text("Ajoutez cette source dans SideStore pour installer et mettre à jour l'application en quelques secondes.")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)

                HStack(spacing: 8) {
                    Text(Self.sideStoreSourceURL)
                        .font(.caption2.monospaced())
                        .foregroundStyle(NoopTheme.textPrimary)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Button {
                        UIPasteboard.general.string = Self.sideStoreSourceURL
                        copiedSideStoreURL = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            copiedSideStoreURL = false
                        }
                    } label: {
                        Label("Copier", systemImage: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                    }
                    if copiedSideStoreURL {
                        Text("Copié !")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(NoopTheme.recoveryGreen)
                    }
                }
            }
            .noopCard(padding: 16)
        }
    }

    // MARK: - Helpers

    private func syncDraftFieldsFromAppState() {
        draftAiProvider = appState.aiProvider
        draftAiModel = appState.aiModel
        draftWhoopClientId = appState.whoopClientId
        draftWhoopRedirectUri = appState.whoopRedirectUri
        draftAiKey = ""
        draftWhoopClientSecret = ""
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .foregroundStyle(NoopTheme.textPrimary)
    }

    private func statusPill(label: String, color: Color) -> some View {
        Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.18))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private func checklistRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(width: 22, height: 22)
                .background(NoopTheme.border)
                .clipShape(Circle())
            Text(text)
                .font(.caption)
                .foregroundStyle(NoopTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func labeledField<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(NoopTheme.textSecondary)
            content()
                .padding(10)
                .background(NoopTheme.cardElevated)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}