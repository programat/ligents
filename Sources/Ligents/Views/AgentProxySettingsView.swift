import SwiftUI

struct AgentProxySettingsView: View {
    @Bindable var model: AppModel
    @State private var draft = AgentProxySettings.disabled
    @State private var portText = ""
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var didLoadDraft = false

    private var previewSettings: AgentProxySettings {
        draftWithResolvedPort().normalized()
    }

    private var hasChanges: Bool {
        previewSettings != model.agentProxySettings.normalized()
    }

    private var canApply: Bool {
        hasChanges && previewSettings.validationMessage == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(title: "Network") {
                Button("Apply", systemImage: "checkmark") {
                    commitDraft()
                }
                .disabled(!canApply)
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: SettingsLayout.stackSpacing) {
                    proxyCard
                }
                .frame(maxWidth: SettingsLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SettingsLayout.horizontalPadding)
                .padding(.vertical, SettingsLayout.verticalPadding)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear(perform: loadDraftIfNeeded)
        .onChange(of: model.agentProxySettings) { _, newValue in
            guard !hasChanges else {
                return
            }

            loadDraft(from: newValue)
        }
    }

    private var proxyCard: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    fieldLabel("Agent proxy")
                    Picker("Agent proxy", selection: modeBinding.animation(reduced ? nil : LigentsMotion.reveal)) {
                        ForEach(AgentProxyMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .fixedSize()
                }

                if draft.isEnabled {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                        GridRow {
                            fieldLabel("Host")
                            TextField("Host", text: $draft.host, prompt: Text(draft.mode.defaultHost))
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 300)
                        }

                        GridRow {
                            fieldLabel("Port")
                            TextField("Port", text: portTextBinding, prompt: Text(defaultPortText))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 120)
                        }

                        GridRow {
                            fieldLabel("Username")
                            TextField("Username", text: $draft.username, prompt: Text("Optional"))
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 300)
                        }

                        GridRow {
                            fieldLabel("Password")
                            SecureField("Password", text: $draft.password, prompt: Text("Optional"))
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 300)
                        }
                    }

                    Toggle("Bypass localhost", isOn: $draft.bypassLocalAddresses)
                        .toggleStyle(.checkbox)
                        .padding(.leading, SettingsLayout.labelWidth + 14)

                    if let message = previewSettings.validationMessage {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red).font(.callout)
                    } else if let address = previewSettings.redactedProxyURLString {
                        Text(address).font(.system(.callout, design: .monospaced))
                            .foregroundStyle(.secondary).textSelection(.enabled)
                            .lineLimit(1).truncationMode(.middle)
                            .padding(.leading, SettingsLayout.labelWidth + 14)
                    }
                }
            }
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .frame(width: SettingsLayout.labelWidth, alignment: .leading)
    }

    private var modeBinding: Binding<AgentProxyMode> {
        Binding(
            get: {
                draft.mode
            },
            set: { newValue in
                let previousDefaultPort = draft.mode.defaultPort
                draft.mode = newValue
                if newValue == .off {
                    portText = ""
                    return
                }

                if draft.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draft.host = newValue.defaultHost
                }

                let trimmedPort = portText.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedPort.isEmpty || trimmedPort == String(previousDefaultPort) {
                    portText = String(newValue.defaultPort)
                }
            }
        )
    }

    private var portTextBinding: Binding<String> {
        Binding(
            get: {
                portText
            },
            set: { newValue in
                portText = newValue.filter(\.isNumber)
            }
        )
    }

    private var defaultPortText: String {
        String(draft.mode.defaultPort)
    }

    private func loadDraftIfNeeded() {
        guard !didLoadDraft else {
            return
        }

        didLoadDraft = true
        loadDraft(from: model.agentProxySettings)
    }

    private func loadDraft(from settings: AgentProxySettings) {
        let normalized = settings.normalized()
        draft = normalized
        portText = normalized.isEnabled && normalized.port > 0 ? String(normalized.port) : ""
    }

    private func commitDraft() {
        let resolved = previewSettings
        guard canApply, resolved != model.agentProxySettings.normalized() else {
            return
        }

        model.updateAgentProxySettings(resolved)
        loadDraft(from: resolved)
    }

    private func draftWithResolvedPort() -> AgentProxySettings {
        var resolved = draft
        let trimmedPort = portText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedPort.isEmpty {
            resolved.port = resolved.mode.defaultPort
        } else {
            resolved.port = Int(trimmedPort) ?? 0
        }
        return resolved
    }
}
