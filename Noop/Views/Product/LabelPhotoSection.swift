import AVFoundation
import NoopCore
import PhotosUI
import SwiftUI

/// Reads a nutrition label from a photo, on the iPhone. The photo is neither sent nor kept.
struct LabelPhotoSection: View {
    let onRead: (NutritionLabel) -> Void

    @Environment(\.openURL) private var openURL

    @State private var showsCamera = false
    @State private var showsPicker = false
    @State private var picked: PhotosPickerItem?
    @State private var isReading = false
    @State private var message: String?
    @State private var isRefused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Menu {
                    Button("Prendre une photo") { openCamera() }
                    Button("Choisir une photo") { showsPicker = true }
                } label: {
                    label
                }
                .buttonStyle(.bordered)
                .tint(NoopTheme.strainCyan)
                .disabled(isReading)
            } else {
                Button { showsPicker = true } label: { label }
                    .buttonStyle(.bordered)
                    .tint(NoopTheme.strainCyan)
                    .disabled(isReading)
            }
            if let message {
                FormMessage(text: message)
            }
            if isRefused {
                SettingsButton(title: "Ouvrir les réglages") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        }
        .photosPicker(isPresented: $showsPicker, selection: $picked, matching: .images)
        .fullScreenCover(isPresented: $showsCamera) {
            CameraPicker { image in
                showsCamera = false
                if let image { read { image } }
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) {
            guard let item = picked else { return }
            picked = nil
            read { try await item.loadTransferable(type: Data.self).flatMap(UIImage.init(data:)) }
        }
    }

    private var label: some View {
        HStack(spacing: 8) {
            if isReading {
                ProgressView()
            }
            Text("Lire l'étiquette")
                .font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, minHeight: 32)
    }

    private func openCamera() {
        message = nil
        isRefused = false
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .denied || status == .restricted {
            isRefused = true
            message = String(localized: "Noop n'a pas accès à l'appareil photo. Autorise-le dans les réglages, ou choisis une photo.")
        } else {
            showsCamera = true
        }
    }

    private func read(_ photo: @escaping () async throws -> UIImage?) {
        isReading = true
        message = nil
        isRefused = false
        Task {
            defer { isReading = false }
            do {
                guard let image = try await photo() else {
                    message = String(localized: "Impossible d'ouvrir cette photo.")
                    return
                }
                let label = NutritionLabelReader.read(try await LabelTextRecognizer.lines(in: image))
                if label.isEmpty {
                    message = String(localized: "Rien n'a pu être lu. Réessaie avec une photo nette, ou saisis les valeurs.")
                } else {
                    onRead(label)
                    message = String(localized: "Vérifie les valeurs avant d'enregistrer.")
                }
            } catch {
                message = String(localized: "Impossible de lire cette photo. Réessaie, ou saisis les valeurs.")
            }
        }
    }
}
