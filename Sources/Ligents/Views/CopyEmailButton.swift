import SwiftUI

struct CopyEmailButton: View {
    let email: String?
    var body: some View {
        if let email, !email.isEmpty {
            CopyValueButton(value: email, label: "Copy email")
        }
    }
}

struct CopyValueButton: View {
    let value: String
    let label: String
    @State private var receipt: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Button {
            if PasteboardWriter.copy(value) { receipt = UUID() }
        } label: {
            Image(systemName: receipt == nil ? "doc.on.doc" : "checkmark")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(receipt == nil ? Color.secondary : .accentColor)
                .contentTransition(.opacity)
                .animation(reduced ? nil : LigentsMotion.hover, value: receipt)
        }
        .buttonStyle(FeedbackButtonStyle(surface: .icon))
        .help(receipt == nil ? label : "Copied")
        .accessibilityLabel(receipt == nil ? label : "Copied")
        .onChange(of: value) { receipt = nil }
        .task(id: receipt) {
            guard receipt != nil else { return }
            do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
            receipt = nil
        }
    }
}
