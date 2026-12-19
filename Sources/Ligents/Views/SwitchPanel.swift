import SwiftUI

struct SwitchPanel: View {
    let session: DesktopSession
    let profiles: [ProviderProfile]
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Group {
            if let request = session.request {
                let source = request.source.menuName(among: profiles)
                let destination = request.destination.menuName(among: profiles)
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(source).foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text(destination).fontWeight(.semibold).layoutPriority(1)
                        }
                        .font(.headline).lineLimit(1).truncationMode(.middle)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Switch from \(source) to \(destination)")
                        if let email = request.destination.email {
                            Text(email).font(.callout).foregroundStyle(.secondary)
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Divider()
                    if let phase = session.phase {
                        progress(phase)
                    } else {
                        Text("Quit Desktop, CLI and IDE sessions first. Ligents saves the current login in Keychain and replaces their shared sign-in.")
                        Text("Local context may be visible to \(destination). Some chats may stay with the previous account.")
                            .foregroundStyle(.secondary)
                        HStack {
                            Spacer()
                            Button("Cancel") { session.cancel() }.keyboardShortcut(.cancelAction)
                            Button("Switch & Open") {
                                Task { await session.confirm(in: profiles) }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!session.online)
                        }
                        .padding(.top, 6)
                    }
                }
                .font(.callout)
                .padding(.vertical, 6)
            } else if let message = session.message {
                HStack(spacing: 8) {
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let target = session.retryTarget {
                        Button("Retry…") { session.propose(target, in: profiles) }
                            .disabled(!session.online || !session.snapshot(profiles, [], metric: .session).targets.contains { $0.id == target })
                    }
                    Button("Dismiss", systemImage: "xmark") { session.cancel() }
                        .labelStyle(.iconOnly).buttonStyle(FeedbackButtonStyle(surface: .icon))
                        .font(.system(size: 11, weight: .medium)).help("Dismiss")
                }
                .frame(minHeight: 28)
            }
        }
        .padding(.horizontal, 6)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func progress(_ phase: SwitchPhase) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if phase == .recovering {
                progressRow(phase, current: phase, done: false)
            } else {
                progressRow(.checking, current: phase, done: phase != .checking)
                progressRow(.restarting, current: phase, done: phase == .verifying)
                progressRow(.verifying, current: phase, done: false)
            }
            Text("No messages sent.").foregroundStyle(.secondary)
        }
        .animation(reduced ? nil : LigentsMotion.hover, value: phase)
    }

    private func progressRow(_ stage: SwitchPhase, current: SwitchPhase, done: Bool) -> some View {
        HStack(spacing: 8) {
            Group {
                if current == stage {
                    if reduced {
                        Image(systemName: "circle.inset.filled").foregroundStyle(.tint)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                } else {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                }
            }.frame(width: 16, height: 18)
            Text(stage.rawValue).fontWeight(current == stage ? .semibold : .regular)
        }
        .foregroundStyle(stage == current ? .primary : .secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stage.rawValue), \(done ? "complete" : current == stage ? "in progress" : "waiting")")
    }
}
