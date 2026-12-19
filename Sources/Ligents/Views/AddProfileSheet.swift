import SwiftUI

struct AddProfileSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Codex profile").font(.headline)
            Text("Sign in through your browser. Ligents keeps this login separate from Desktop.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Continue in browser") {
                    guard let profile = model.createProfile(provider: .codex) else { return }
                    model.startBrowserAuth(for: profile)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 348)
    }
}
