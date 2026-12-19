import SwiftUI

struct SystemSettingsView: View {
    @Bindable var model: AppModel
    @AppStorage(MenuBarState.preference) private var metric = MenuMetric.automatic

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(title: "System") {
                Button("Refresh", systemImage: "arrow.clockwise") {
                    model.refreshLaunchAtLoginStatus()
                }

                Button("Login Items", systemImage: "gearshape") {
                    model.openLoginItemsSettings()
                }
            }

            Divider()

            Form {
                Section {
                    Picker("Remaining limit", selection: $metric) {
                        Text("Auto").tag(MenuMetric.automatic)
                        Text("Session").tag(MenuMetric.session)
                        Text("Week").tag(MenuMetric.weekly)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize(horizontal: true, vertical: false)
                } header: {
                    Text("Menu bar")
                } footer: {
                    switch metric {
                    case .automatic:
                        Text("Uses the session limit, or the week for weekly-only plans.")
                    case .session:
                        Text("Shows the session balance. A dash means it’s unavailable.")
                    case .weekly:
                        Text("Shows the weekly balance. A dash means it’s unavailable.")
                    }
                }

                Section {
                    Toggle(isOn: launchAtLoginBinding) {
                        Text("Open at Login")
                        if !model.launchAtLoginState.status.canUseToggle || model.launchAtLoginState.status == .requiresApproval {
                            Text(model.launchAtLoginState.status.displayName).foregroundStyle(statusForegroundStyle)
                        }
                    }
                    .toggleStyle(.switch)
                    .disabled(!model.launchAtLoginState.status.canUseToggle)

                    if let error = model.launchAtLoginState.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    }

                    if model.launchAtLoginState.status == .requiresApproval {
                        Button("Remove Registration") { model.setLaunchAtLoginRegistered(false) }
                    }
                }
            }
            .formStyle(.grouped)
            .controlSize(.small)
        }
        .onAppear { model.refreshLaunchAtLoginStatus() }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: {
                model.launchAtLoginState.status.isEnabled
            },
            set: { registered in
                model.setLaunchAtLoginRegistered(registered)
            }
        )
    }

    private var statusForegroundStyle: Color {
        switch model.launchAtLoginState.status {
        case .enabled:
            .green
        case .requiresApproval:
            .orange
        case .notRegistered, .notFound, .unknown:
            .secondary
        }
    }
}
