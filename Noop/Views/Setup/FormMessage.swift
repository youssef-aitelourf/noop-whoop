import SwiftUI

/// What went wrong, shown next to where the user acted.
struct FormMessage: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.footnote)
            .foregroundStyle(NoopTheme.recoveryYellow)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
