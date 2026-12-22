import SwiftUI

/// `JournalView` has its own title bar, so it is shown in a sheet with only a close button added above.
struct JournalSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Fermer") { dismiss() }
                    .fontWeight(.semibold)
                    .tint(NoopTheme.strainCyan)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            JournalView()
        }
        .background(NoopTheme.background.ignoresSafeArea())
    }
}
