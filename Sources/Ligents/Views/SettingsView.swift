import SwiftUI

enum SettingsWindowMetrics {
    static let headerHeight: CGFloat = 44
    static let minWidth: CGFloat = 678
    static let idealWidth: CGFloat = 722
    static let maxWidth: CGFloat = 980
    static let minHeight: CGFloat = 436
    static let idealHeight: CGFloat = 478
    static let maxHeight: CGFloat = 740
}

struct SettingsView: View {
    @Bindable var model: AppModel
    @AppStorage("settings.selection") private var selectionRawValue = SettingsSection.profiles.rawValue

    private var selection: Binding<SettingsSection?> {
        Binding(
            get: {
                SettingsSection(rawValue: selectionRawValue) ?? .profiles
            },
            set: { newValue in
                selectionRawValue = (newValue ?? .profiles).rawValue
            }
        )
    }

    private var currentSelection: SettingsSection {
        SettingsSection(rawValue: selectionRawValue) ?? .profiles
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Ligents")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, SettingsLayout.horizontalPadding)
                    .frame(height: SettingsWindowMetrics.headerHeight)
                Divider()
                List(SettingsSection.allCases, selection: selection) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                        .tag(section)
                }
                .listStyle(.sidebar)
                .controlSize(.small)
                .scrollContentBackground(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(width: 158)
            .background(.bar)
            Divider()
            SettingsDetailPane {
                switch currentSelection {
                case .profiles:
                    ProfilesSettingsView(model: model)
                case .pings:
                    PingSettingsView(model: model, selection: selection)
                case .system:
                    SystemSettingsView(model: model)
                case .network:
                    AgentProxySettingsView(model: model)
                case .notifications:
                    NotificationsSettingsView(model: model)
                case .diagnostics:
                    DiagnosticsSettingsView(model: model)
                }
            }
        }
        .frame(
            minWidth: SettingsWindowMetrics.minWidth,
            idealWidth: SettingsWindowMetrics.idealWidth,
            maxWidth: SettingsWindowMetrics.maxWidth,
            minHeight: SettingsWindowMetrics.minHeight,
            idealHeight: SettingsWindowMetrics.idealHeight,
            maxHeight: SettingsWindowMetrics.maxHeight
        )
    }
}

private struct SettingsDetailPane<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(
                maxWidth: SettingsLayout.wideContentMaxWidth + SettingsLayout.horizontalPadding * 2,
                maxHeight: .infinity,
                alignment: .topLeading
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case profiles
    case system
    case notifications
    case pings
    case network
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .profiles:
            "Profiles"
        case .pings:
            "Readiness"
        case .system:
            "System"
        case .network:
            "Network"
        case .notifications:
            "Notifications"
        case .diagnostics:
            "Diagnostics"
        }
    }

    var systemImage: String {
        switch self {
        case .profiles:
            "person.2"
        case .pings:
            "wave.3.right.circle"
        case .system:
            "menubar.rectangle"
        case .network:
            "network"
        case .notifications:
            "bell"
        case .diagnostics:
            "stethoscope"
        }
    }
}
