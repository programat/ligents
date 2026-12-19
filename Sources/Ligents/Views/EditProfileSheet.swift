import SwiftUI

struct EditProfileSheet: View {
    @Bindable var model: AppModel
    let profile: ProviderProfile

    @Environment(\.dismiss) private var dismiss
    @State private var displayName: String
    @State private var email: String
    @State private var planType: String

    init(model: AppModel, profile: ProviderProfile) {
        self.model = model
        self.profile = profile
        _displayName = State(initialValue: profile.displayName)
        _email = State(initialValue: profile.email ?? "")
        _planType = State(initialValue: profile.planType ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Edit profile").font(.headline)
            Form {
                TextField("Display Name", text: $displayName)
                TextField("Email", text: $email)
                TextField("Plan", text: $planType)
            }
            .formStyle(.columns)

            HStack {
                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Save") {
                    model.updateProfile(
                        profile,
                        displayName: displayName,
                        email: email,
                        planType: planType
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 360)
    }
}
