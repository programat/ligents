import SwiftUI
import Testing
@testable import Ligents

@MainActor @Test func menuShortcuts() async throws {
    let m = MenuFixture()
    let session = DesktopSession(connection: TestConnection(), resolver: m.desktop)
    var refreshed = 0
    var opened = false
    let suite = "test." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = AccountMenu(snapshot: m.snapshot(), session: session, pins: [m.profiles[1].id],
                           refresh: { refreshed += 1 }, pin: { _ in }, settings: { _ in opened = true })
        .defaultAppStorage(defaults)
    let host = NSHostingView(rootView: root)
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    for key in ["r", ","] {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: key,
            charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == "r" ? 15 : 43))
        #expect(window.performKeyEquivalent(with: event))
    }
    await Task.yield()
    #expect(refreshed == 1)
    #expect(opened)
    for pinnedOnly in [true, false] {
        let toggle = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "P",
            charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35))
        #expect(window.performKeyEquivalent(with: toggle))
        await Task.yield()
        #expect(defaults.bool(forKey: "menu.pinnedOnly") == pinnedOnly)
    }
    session.propose(m.profiles[1].id, in: m.profiles)
    let confirmation = NSHostingView(rootView: SwitchPanel(session: session, profiles: m.profiles))
    window.contentView = confirmation
    confirmation.layoutSubtreeIfNeeded()
    let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
        charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
    #expect(window.performKeyEquivalent(with: escape))
    await Task.yield()
    #expect(session.request == nil)
    #expect(session.phase == nil)
}
