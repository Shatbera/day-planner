import SwiftUI

enum PlannerTheme {
    static let background = Color("PlannerBackground")
    static let surface = Color("PlannerSurface")
    static let ink = Color("PlannerInk")
    static let secondaryText = Color("PlannerSecondaryText")
    static let mutedText = Color("PlannerMutedText")
    static let separator = Color("PlannerBorder")
    static let accent = Color("AccentColor")
    static let currentTime = Color("PlannerCurrentTime")
    static let blockFill = Color("PlannerBlockFill")
    static let completion = Color("PlannerCompletion")
}

extension View {
    func plannerCard() -> some View {
        background(PlannerTheme.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .stroke(PlannerTheme.separator.opacity(0.7), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.05), radius: 14, y: 5)
    }
}

