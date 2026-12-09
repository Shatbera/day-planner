import SwiftUI

struct AIPlanDraftBar: View {
    let canApply: Bool
    let onApply: () -> Void
    let onDiscard: () -> Void
    let onAdjust: (() -> Void)?

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                actions(discard: discard.buttonStyle(.glass), adjust: adjust.buttonStyle(.glass),
                        apply: apply.buttonStyle(.glassProminent))
            } else {
                actions(
                    discard: discard.buttonStyle(.bordered).background(.regularMaterial, in: Capsule()),
                    adjust: adjust.buttonStyle(.bordered).background(.regularMaterial, in: Capsule()),
                    apply: apply.buttonStyle(.borderedProminent)
                )
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var discard: some View {
        Button("Discard", action: onDiscard)
            .accessibilityIdentifier("ai-discard")
    }

    private var apply: some View {
        Button("Apply", action: onApply)
            .disabled(!canApply)
            .accessibilityLabel("Apply plan")
            .accessibilityIdentifier("ai-apply")
    }

    @ViewBuilder private var adjust: some View {
        if let onAdjust {
            Button("Adjust", action: onAdjust)
                .accessibilityIdentifier("ai-adjust")
        }
    }

    private func actions(discard: some View, adjust: some View, apply: some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                discard.fixedSize()
                adjust.fixedSize()
                apply.fixedSize()
            }
            VStack(spacing: 8) {
                discard
                adjust
                apply
            }
        }
        .frame(maxWidth: .infinity)
    }
}
