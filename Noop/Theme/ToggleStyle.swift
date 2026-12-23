import SwiftUI

/// Switch in ink. On and off differ by the position, the fill and a mark, not by a color.
/// The system switch tinted with ink would hide its white knob in dark mode.
struct NoopToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration)
    }

    private struct Face: View {
        let configuration: Configuration

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack(spacing: NoopTheme.Space.s) {
                    configuration.label
                        .frame(maxWidth: .infinity, alignment: .leading)
                    knob
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.5)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .toggleStyle(.switch)
            }
        }

        private var knob: some View {
            let isOn = configuration.isOn
            return Capsule()
                .fill(isOn ? NoopTheme.accent : NoopTheme.track)
                .overlay {
                    if !isOn { Capsule().strokeBorder(NoopTheme.textMuted, lineWidth: 2) }
                }
                .overlay(alignment: .leading) {
                    if isOn {
                        Capsule()
                            .fill(NoopTheme.onAccent)
                            .frame(width: 2, height: 11)
                            .padding(.leading, 11)
                    }
                }
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle()
                        .fill(isOn ? NoopTheme.onAccent : NoopTheme.textMuted)
                        .padding(4)
                }
                .frame(width: 52, height: 32)
                .animation(reduceMotion ? nil : .snappy, value: isOn)
        }
    }
}

extension ToggleStyle where Self == NoopToggleStyle {
    static var noop: NoopToggleStyle { NoopToggleStyle() }
}
