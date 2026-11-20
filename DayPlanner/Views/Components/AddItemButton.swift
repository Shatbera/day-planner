import SwiftUI

struct AddItemButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            button
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
        } else {
            button
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .controlSize(.large)
        }
    }

    private var button: some View {
        Button(action: action) {
            Label("Add Item", systemImage: "plus")
                .labelStyle(.iconOnly)
                .font(.title3.weight(.semibold))
                .frame(width: 28, height: 28)
        }
        .accessibilityIdentifier("add-item")
    }
}
