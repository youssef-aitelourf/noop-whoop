import SwiftUI

/// The way in when the camera cannot read the code.
struct BarcodeEntryField: View {
    let onSubmit: ([String]) -> Void

    @State private var digits = ""
    @State private var isInvalid = false
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            TextField("Chiffres du code-barres", text: $digits)
                .keyboardType(.numberPad)
                .focused($isTyping)
                .font(.title3)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
                .noopField(isFocused: isTyping)
                .onChange(of: digits) { isInvalid = false }
            if isInvalid {
                FormMessage(text: String(localized: "Ce code n'est pas valide. Vérifie les chiffres."))
            }
            SettingsButton(title: "Chercher", isProminent: true) {
                if let codes = Barcode.candidates(digits) {
                    isTyping = false
                    onSubmit(codes)
                } else {
                    isInvalid = true
                }
            }
            .disabled(digits.isEmpty)
        }
        .noopCard()
    }
}
