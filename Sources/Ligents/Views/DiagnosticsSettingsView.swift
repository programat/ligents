import SwiftUI

struct DiagnosticsSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(title: "Diagnostics") {
                Button("Add Dev Fixture", systemImage: "wrench.and.screwdriver") {
                    model.addDevelopmentFixture()
                }
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: SettingsLayout.stackSpacing) {
                    SettingsCard {
                        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                            GridRow {
                                Text("Profiles")
                                    .foregroundStyle(.secondary)
                                Text("\(model.codexProfiles.count)")
                            }

                            GridRow {
                                Text("Usage windows")
                                    .foregroundStyle(.secondary)
                                Text("\(model.codexProfiles.reduce(0) { $0 + model.usageWindows(for: $1.id).count })")
                            }

                            GridRow {
                                Text("State file")
                                    .foregroundStyle(.secondary)
                                Text(model.persistenceLocation)
                                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                            }

                            GridRow {
                                Text("Profile root")
                                    .foregroundStyle(.secondary)
                                Text(model.profileStorageRoot)
                                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                            }

                            GridRow {
                                Text("Notifications")
                                    .foregroundStyle(.secondary)
                                Text(model.notificationAuthorizationState.displayName)
                            }
                        }
                    }

                }
                .frame(maxWidth: SettingsLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SettingsLayout.horizontalPadding)
                .padding(.vertical, SettingsLayout.verticalPadding)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
