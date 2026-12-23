import NoopCore
import SwiftUI

struct CoachHistoryActionRow: View {
    let event: CoachLogEvent

    var body: some View {
        let outcome = event.outcome ?? .accepted
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
                Image(systemName: symbol(outcome))
                    .foregroundStyle(color(outcome))
                    .accessibilityHidden(true)
                Text(word(outcome))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: SessionTime.text(event.at))
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textMuted)
            }
            if let action = event.action {
                Text(verbatim: action.historyTitle)
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            if let before = event.before {
                Text("Avant : \(before)")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            if let detail = event.detail {
                Text(verbatim: detail)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
        .accessibilityElement(children: .combine)
    }

    private func word(_ outcome: CoachLogEvent.Outcome) -> LocalizedStringKey {
        switch outcome {
        case .accepted: "Accepté"
        case .refused: "Refusé"
        case .failed: "Échec"
        }
    }

    private func symbol(_ outcome: CoachLogEvent.Outcome) -> String {
        switch outcome {
        case .accepted: "checkmark.circle.fill"
        case .refused: "xmark.circle"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private func color(_ outcome: CoachLogEvent.Outcome) -> Color {
        switch outcome {
        case .accepted: NoopTheme.recoveryGreen
        case .refused: NoopTheme.textSecondary
        case .failed: NoopTheme.recoveryYellow
        }
    }
}

struct CoachHistoryMessageRow: View {
    let message: CoachMessage

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            HStack(alignment: .firstTextBaseline) {
                Text(message.role == .user ? "Toi" : "Coach IA")
                    .font(.footnote.weight(.semibold))
                Spacer(minLength: 0)
                Text(verbatim: SessionTime.text(message.timestamp))
                    .font(.footnote)
                    .monospacedDigit()
            }
            .foregroundStyle(NoopTheme.textSecondary)
            Text(CoachMessageView.readable(message.content))
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textPrimary)
            if let visuals = message.visuals, !visuals.isEmpty {
                let names = visuals.map(\.name).formatted(.list(type: .and).locale(AppLocale.current))
                Text("Visuels : \(names).")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .padding(NoopTheme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            message.role == .user ? NoopTheme.cardElevated : NoopTheme.card,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        )
        .noopContrastOutline(RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
