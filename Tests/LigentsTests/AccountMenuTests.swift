import SwiftUI
import Testing
@testable import Ligents

@MainActor
final class TestConnection: DesktopConnection {
    var current: DesktopIdentity?
    var outcome = SwitchOutcome.unknown
    var count = 0
    var wait = false

    func currentIdentity() async -> DesktopIdentity? { current }

    func perform(_ request: SwitchRequest, phase: @escaping @MainActor (SwitchPhase) -> Void) async -> SwitchOutcome {
        count += 1
        phase(.restarting)
        while wait { await Task.yield() }
        phase(.verifying)
        return outcome
    }
}

@MainActor @Test func cancelAndConfirm() async {
    var m = MenuFixture()
    let connection = TestConnection()
    let session = DesktopSession(connection: connection, resolver: m.desktop)
    let target = m.profiles[1].id
    session.propose(target, in: m.profiles)
    session.cancel()
    await session.confirm(in: m.profiles)
    #expect(connection.count == 0)
    session.propose(target, in: m.profiles)
    m.profiles[1].email = "new@example.com"
    await session.confirm(in: m.profiles)
    #expect(connection.count == 0)
    m = MenuFixture()
    let reconnected = DesktopSession(connection: connection, resolver: m.desktop)
    reconnected.propose(m.profiles[1].id, in: m.profiles)
    connection.wait = true
    connection.outcome = .verified(m.work)
    let first = Task { await reconnected.confirm(in: m.profiles) }
    for _ in 0..<100 where connection.count == 0 { await Task.yield() }
    #expect(reconnected.phase == .restarting)
    reconnected.cancel()
    #expect(reconnected.request != nil)
    connection.wait = false
    await reconnected.confirm(in: m.profiles)
    await first.value
    #expect(connection.count == 1)
    let verified = reconnected.snapshot(m.profiles, [], metric: .session)
    #expect(verified.active?.id == m.profiles[1].id)
    #expect(verified.indicator.text == "—")
}

@MainActor @Test func renderAccountMenu() async throws {
    guard let directory = ProcessInfo.processInfo.environment["LIGENTS_RENDER_DIR"] else { return }
    for variant in ["light", "dark", "monitor", "confirm", "waiting", "retry", "many", "empty", "hour", "week", "mixed", "long", "none", "credits", "missingReset", "pinned", "collapsed", "detail", "target", "refresh", "success"] {
        var m = MenuFixture(f: Fixture(now: .now))
        m.profiles[0].planType = variant == "long" ? "Enterprise" : "pro"
        m.profiles[1].planType = "business"
        if variant == "many" {
            for index in 3...8 {
                m.profiles.append(m.f.profile(String(repeating: "Long name \(index) ", count: 5)))
            }
        }
        if variant == "long" {
            m.profiles[0].displayName = String(repeating: "Example ", count: 10)
            m.profiles[1].displayName = "Work • a very long company name"
            m.windows[0].remainingPercent = 100
            m.windows[1].remainingPercent = 0
            m.windows[0].durationMinutes = nil
        }
        if variant == "empty" { m.profiles = [] }
        if variant == "monitor" { m.desktop = .init() }
        m.windows[0].resetsAt = m.f.now.addingTimeInterval(6120)
        m.windows[1].resetsAt = m.f.now.addingTimeInterval(259200)
        m.windows[2].durationMinutes = 300
        m.windows[2].resetsAt = m.f.now.addingTimeInterval(11220)
        m.windows[3].resetsAt = m.f.now.addingTimeInterval(345600)
        if variant == "missingReset" { m.windows[0].resetsAt = nil }
        if ["mixed", "dark", "long", "credits", "detail"].contains(variant) {
            m.profiles[0].credits = .amount(245)
        }
        if variant == "credits" {
            m.profiles[0].credits = .amount(Decimal(123456789) / 100)
            m.profiles[1].credits = .unlimited
        }
        if variant == "hour" || variant == "mixed" {
            m.windows[0].durationMinutes = 60
            m.windows[0].resetsAt = m.f.now.addingTimeInterval(1800)
        }
        if variant == "mixed" { m.windows.remove(at: 2) }
        if variant == "week" { m.windows.removeAll { $0.kind == .session } }
        if variant == "none" { m.windows = [] }
        let connection = TestConnection()
        let session = DesktopSession(connection: connection, resolver: m.desktop)
        var pending: Task<Void, Never>?
        if ["confirm", "waiting", "retry"].contains(variant) {
            session.propose(m.profiles[1].id, in: m.profiles)
            if variant == "retry" {
                connection.outcome = .restored(m.personal)
                await session.confirm(in: m.profiles)
            } else if variant == "waiting" {
                connection.wait = true
                pending = Task { await session.confirm(in: m.profiles) }
                for _ in 0..<100 where connection.count == 0 { await Task.yield() }
            }
        }
        if variant == "success" {
            session.propose(m.profiles[1].id, in: m.profiles)
            connection.outcome = .verified(m.work)
            await session.confirm(in: m.profiles)
            m.desktop.receive(m.work, generation: m.desktop.generation)
        }
        let showPins = variant == "pinned" || variant == "collapsed"
        if showPins {
            m.desktop = .init()
            m.profiles[0].displayName = "Codex Profile"
            m.profiles[0].email = "studio+team@example.org"
            m.profiles[1].displayName = "Codex Profile"
            m.profiles[1].email = "a.long.personal.login+mac@example.com"
            m.profiles[0].credits = .amount(Decimal(3186917299) / 100000)
            let pinnedID = m.profiles[0].id
            m.windows.removeAll { $0.kind == .session && $0.profileId == pinnedID }
        }
        let state = m.snapshot(metric: variant == "week" ? .weekly : .session, supported: variant != "monitor" && !showPins)
        let page: AccountMenu.Page = switch variant {
        case "detail": .details(m.profiles[0].id)
        case "target": .details(m.profiles[1].id)
        default: .overview
        }
        let suite = "test." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(variant == "collapsed", forKey: "menu.pinnedOnly")
        let view = AccountMenu(snapshot: state, session: session, pins: showPins ? [m.profiles[0].id] : [],
                               refreshing: variant == "refresh", refresh: {}, pin: { _ in }, settings: { _ in }, page: page)
            .defaultAppStorage(defaults)
            .background(variant == "dark" ? Color(white: 0.13) : Color(white: 0.975))
            .environment(\.colorScheme, variant == "dark" ? .dark : .light)
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        #expect(size.width == 324)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: variant == "dark" ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        let data = try #require(image.representation(using: .png, properties: [:]))
        connection.wait = false
        await pending?.value
        try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(variant + ".png"))
    }
}

@MainActor @Test func retryRechecksTheTarget() async {
    var m = MenuFixture()
    let connection = TestConnection()
    let session = DesktopSession(connection: connection, resolver: m.desktop)
    connection.outcome = .restored(m.personal)
    session.propose(m.profiles[1].id, in: m.profiles)
    await session.confirm(in: m.profiles)
    guard let target = session.retryTarget else { Issue.record("Missing retry"); return }
    session.propose(target, in: m.profiles)
    #expect(session.request?.destination.id == target)
    #expect(connection.count == 1)
    m.profiles[1].status = .disabled
    await session.confirm(in: m.profiles)
    #expect(connection.count == 1)
    #expect(session.request == nil)
}
