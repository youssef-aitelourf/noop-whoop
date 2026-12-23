import AVFoundation
import NoopCore
import SwiftUI
import VisionKit

/// Full-screen search of a product by its barcode, with the camera or typed digits.
struct BarcodeScannerView: View {
    let onFound: (Food) -> Void
    /// Called with the barcode of a product nobody knows yet.
    let onCreate: (String) -> Void

    private enum Step: Equatable {
        case camera
        case typing
        case looking([String], attempt: Int)
        case unknown(String)
        case failed([String], message: String, attempt: Int)
    }

    private enum Camera {
        case checking, ready, refused, unsupported, unavailable
    }

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var step = Step.camera
    @State private var camera = Camera.checking

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(NoopTheme.background.ignoresSafeArea())
                .navigationTitle("Code-barres")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer") { dismiss() }
                    }
                }
        }
        // Again on the way back from the iPhone's settings.
        .task(id: scenePhase) { await checkCamera() }
        .task(id: step) { await lookUp() }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .camera where camera == .ready:
            scanning
        case .camera, .typing:
            page { entry }
        case let .looking(codes, _):
            page {
                code(codes[0])
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel(Text("Recherche en cours"))
            }
        case let .unknown(barcode):
            page {
                Text("Produit inconnu")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                code(barcode)
                SettingsButton(title: "Créer ce produit", isProminent: true) {
                    onCreate(barcode)
                    dismiss()
                }
                SettingsButton(title: "Scanner un autre produit") { step = .camera }
                SettingsButton(title: "Saisir le code") { step = .typing }
            }
        case let .failed(codes, message, attempt):
            page {
                code(codes[0])
                FormMessage(text: message)
                SettingsButton(title: "Réessayer", isProminent: true) {
                    step = .looking(codes, attempt: attempt + 1)
                }
                SettingsButton(title: "Scanner un autre produit") { step = .camera }
                SettingsButton(title: "Saisir le code") { step = .typing }
            }
        }
    }

    private var scanning: some View {
        BarcodeCameraView(
            onRead: { digits, isUPCE in
                // Once: the camera keeps reporting until it is gone.
                guard step == .camera, let codes = Barcode.candidates(digits, isUPCE: isUPCE) else { return }
                step = .looking(codes, attempt: 0)
            },
            onFailure: { camera = .unavailable }
        )
        .ignoresSafeArea(edges: .bottom)
        .overlay {
            RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
                .strokeBorder(NoopTheme.textPrimary.opacity(0.8), lineWidth: 2)
                .frame(height: 160)
                .padding(.horizontal, 32)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Text("Place le code-barres dans le cadre.")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.center)
                SettingsButton(title: "Saisir le code") { step = .typing }
            }
            .padding(16)
            .background(NoopTheme.background)
        }
        // The camera stays dark. Through the environment: a preferred scheme would leak to the sheet below.
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var entry: some View {
        switch camera {
        case .checking, .ready:
            EmptyView()
        case .refused:
            note("Noop n'a pas accès à l'appareil photo. Autorise-le dans les réglages de l'iPhone, ou saisis le code.")
            SettingsButton(title: "Ouvrir les réglages") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .unsupported:
            note("Cet appareil ne peut pas scanner de code-barres. Saisis les chiffres écrits sous le code.")
        case .unavailable:
            note("L'appareil photo n'est pas disponible pour le moment. Saisis les chiffres écrits sous le code.")
        }
        BarcodeEntryField { step = .looking($0, attempt: 0) }
        if camera == .ready {
            SettingsButton(title: "Revenir à la caméra") { step = .camera }
        }
    }

    private func page(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func code(_ barcode: String) -> some View {
        Text(verbatim: barcode)
            .font(.body)
            .monospacedDigit()
            .foregroundStyle(NoopTheme.textSecondary)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func checkCamera() async {
        guard DataScannerViewController.isSupported else {
            camera = .unsupported
            return
        }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: camera = DataScannerViewController.isAvailable ? .ready : .unavailable
        case .notDetermined: camera = .checking
        default: camera = .refused
        }
    }

    private func lookUp() async {
        guard case let .looking(codes, attempt) = step else { return }
        do {
            for barcode in codes {
                let food = try await appState.nutrition.food(barcode: barcode)
                try Task.checkCancellation()
                if let food {
                    onFound(food)
                    dismiss()
                    return
                }
            }
            step = .unknown(codes[0])
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled {
                step = .failed(codes, message: error.localizedDescription, attempt: attempt)
            }
        }
    }
}
