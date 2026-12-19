import Foundation
import Testing
@testable import Ligents

struct MenuFixture {
    let f: Fixture
    var profiles: [ProviderProfile]
    var desktop = DesktopAccountResolver()
    var windows: [UsageWindow]
    let personal = DesktopIdentity(user: "one", workspace: "home")
    let work = DesktopIdentity(user: "two", workspace: "team")

    init(f: Fixture = Fixture()) {
        self.f = f
        let a = f.profile(), b = f.profile("TISIT")
        profiles = [a, b]
        windows = [f.window(a), f.window(a, 64, weekly: true), f.window(b, 86), f.window(b, 41, weekly: true)]
        windows[0].durationMinutes = 300
        _ = desktop.link(personal, email: a.email!, to: a, consent: true)
        _ = desktop.link(work, email: b.email!, to: b, consent: true)
        desktop.receive(personal, generation: desktop.generation)
    }

    func snapshot(_ age: Double = 0, online: Bool = true, metric: UsageWindowKind = .session,
                  switching: Bool = false, supported: Bool = true) -> MenuBarState {
        MenuBarState(profiles: profiles, windows: windows, desktop: desktop, online: online,
                     now: f.now.addingTimeInterval(age), switching: switching, supported: supported, metric: metric)
    }
}

@Test func desktopEvents() {
    var m = MenuFixture()
    let old = m.desktop.generation
    let wake = m.desktop.invalidate()
    #expect(m.snapshot().active == nil)
    m.desktop.receive(m.work, generation: wake)
    m.desktop.receive(m.personal, generation: old)
    #expect(m.snapshot().indicator.text == "86%")
    let logout = m.desktop.invalidate()
    m.desktop.receive(nil, generation: logout)
    #expect(m.snapshot().active == nil)
    let p = m.profiles[1]
    #expect(m.desktop.link(m.personal, email: p.email!, to: p, consent: true) == false)
    #expect(m.desktop.link(m.work, email: "other@example.com", to: p, consent: true) == false)
    #expect(m.desktop.link(m.work, email: p.email!, to: p, consent: false) == false)
    m.desktop.receive(m.work, generation: logout)
    m.profiles[1].email = "changed@example.com"
    #expect(m.snapshot().active == nil)
}

@Test func measuredWindowOnly() {
    var m = MenuFixture()
    #expect(m.snapshot(179).indicator.text == "12%")
    #expect(m.snapshot(180).indicator.text == "—")
    #expect(m.snapshot(180, metric: .weekly).indicator.text == "—")
    #expect(m.snapshot(online: false).indicator.text == "—")
    #expect(m.snapshot(switching: true).indicator.text == "—")
    #expect(m.snapshot(metric: .weekly).indicator.text == "64%")
    m.windows[0].resetsAt = m.f.now
    #expect(m.snapshot().indicator.text == "—")
    m.windows[0].providerWindowId = "model.primary"
    m.windows[0].resetsAt = nil
    #expect(m.snapshot().indicator.text == "—")
    m.windows.removeFirst()
    #expect(m.snapshot().indicator.text == "—")
}

@Test func percentages() {
    var m = MenuFixture()
    for (amount, label) in [(100.0,"100%"),(9,"9%"),(0.4,"<1%"),(0,"0%"),(3.9,"3%")] {
        m.windows[0].remainingPercent = amount
        #expect(m.snapshot().indicator.text == label)
    }
}

@Test func tableAndTargets() {
    for count in [0, 1, 2, 3, 8] {
        var m = MenuFixture()
        m.profiles = Array(m.profiles.prefix(count))
        while m.profiles.count < count { m.profiles.append(m.f.profile(String(repeating: "Long", count: 30))) }
        let order = m.profiles.map(\.id)
        let targets = m.snapshot().targets
        #expect(targets.count == (count > 1 ? 1 : 0))
        let pins = Array(order.suffix(1))
        let rows = m.snapshot().menuProfiles(pins: pins, pinnedOnly: false)
        #expect(rows.map(\.id) == pins + order.dropLast())
        #expect(m.snapshot().menuProfiles(pins: pins, pinnedOnly: true).map(\.id) == pins)
        #expect(m.snapshot().targets == targets)
        if let target = targets.first, let index = m.profiles.firstIndex(of: target) {
            m.profiles[index].status = .authRequired
            #expect(m.snapshot().targets.isEmpty)
        }
    }
}

@Test func partialRefreshDoesNotResurrectCachedLimits() {
    var m = MenuFixture()
    m.windows = UsageWindowRefreshMerger.merge(refreshedWindows: [m.windows[1]],
        previousWindows: Array(m.windows.prefix(2)), now: m.f.now).displayWindows
    #expect(m.windows.contains { $0.state == .stale })
    #expect(m.snapshot().indicator.text == "—")
    #expect(m.snapshot(metric: .weekly).indicator.text == "64%")
}

@MainActor @Test func adaptiveMenuLimits() {
    var m = MenuFixture()
    let session = DesktopSession(connection: TestConnection(), resolver: m.desktop)
    func snapshot(_ preference: MenuMetric = .automatic) -> MenuBarState {
        session.menuSnapshot(m.profiles, m.windows, preference: preference, at: m.f.now)
    }
    let personal = m.profiles[0]
    #expect(snapshot().summary(for: personal) == "5h 12%  ·  Week 64%")
    m.windows[0].durationMinutes = 60
    #expect(snapshot().summary(for: personal) == "1h 12%  ·  Week 64%")
    #expect(snapshot().indicator.text == "12%")
    #expect(snapshot(.weekly).indicator.text == "64%")
    m.windows[0].state = .stale
    #expect(snapshot().indicator.text == "—")
    m.windows.removeFirst()
    #expect(snapshot().summary(for: personal) == "Week 64%")
    #expect(snapshot().indicator.text == "64%")
    #expect(snapshot(.session).indicator.text == "—")
    m.windows.removeFirst()
    #expect(snapshot().kinds(for: personal).isEmpty)
    #expect(snapshot().indicator.text == "—")
}

@MainActor @Test func savedProfilesStayIntact() throws {
    var prior = AppPersistenceState.empty
    let f = Fixture()
    let active = f.profile()
    var old = f.profile("Old profile")
    old.provider = .legacy
    old.connectionType = .legacy
    prior.profiles = [active, old]
    let restored = try JSONDecoder().decode(AppPersistenceState.self, from: JSONEncoder().encode(prior))
    let model = AppModel(preview: restored)
    #expect(model.codexProfiles == [active])
    #expect(model.profiles == [active, old])
}

@MainActor @Test func accountCreditsAreIndependentOfLimitWindows() throws {
    let m = MenuFixture()
    func report(_ json: String) throws -> UsageReport {
        let result = try JSONDecoder().decode(CodexRateLimitsReadResult.self, from: Data(json.utf8))
        return CodexAdapter().normalize(result: result, profileId: m.profiles[0].id, observedAt: m.f.now)
    }
    let mixed = try report("""
    {"rateLimits":{"credits":{"balance":"99","hasCredits":true,"unlimited":false}},
     "rateLimitsByLimitId":{
        "codex":{"planType":"pro","primary":{"usedPercent":88,"windowDurationMins":60,"resetsAt":1800001800},
                 "secondary":{"usedPercent":36,"windowDurationMins":10080,"resetsAt":1800259200},
                 "credits":{"hasCredits":true,"unlimited":false,"balance":"245.75"}},
        "other":{"credits":{"hasCredits":true,"balance":"600"}}},
     "rateLimitResetCredits":{"availableCount":2}}
    """)
    #expect(mixed.planType == "pro")
    #expect(mixed.credits == .amount(Decimal(24575) / 100))
    #expect(mixed.windows.map(\.resetsAt) == [m.f.now.addingTimeInterval(1800), m.f.now.addingTimeInterval(259200)])
    let legacy = try report(#"{"rateLimits":{"credits":{"balance":"1","hasCredits":true,"unlimited":false}}}"#)
    #expect(legacy.credits == .amount(1))
    #expect(legacy.windows.isEmpty)
    let unlimited = try report(#"{"rateLimits":{"credits":{"unlimited":true,"balance":null}}}"#)
    #expect(unlimited.credits == .unlimited)
    let invalid = try report(#"{"rateLimits":{"credits":{"balance":"5junk"},"secondary":{"usedPercent":10}}}"#)
    #expect(invalid.credits == nil)
    #expect(invalid.windows.count == 1)
    for json in [
        #"{"rateLimitsByLimitId":{"other":{"credits":{"balance":"100"}}}}"#,
        #"{"rateLimits":{"credits":null},"rateLimitResetCredits":{"availableCount":4}}"#,
        #"{"rateLimits":{"credits":{"hasCredits":false,"balance":"0","unlimited":false}}}"#,
        #"{"rateLimits":{"credits":{"hasCredits":true,"balance":null}}}"#
    ] {
        let result = try report(json)
        #expect(result.credits == nil)
    }
}

@Test func onlyShowCurrentAccountCredits() throws {
    var m = MenuFixture()
    m.profiles[0].credits = .amount(245)
    let p = m.profiles[0]
    #expect(m.snapshot().creditLabel(for: p) == "245 credits")
    #expect(m.snapshot().creditLabel(for: m.profiles[1]) == nil)
    #expect(m.snapshot(180).creditLabel(for: p) == nil)
    #expect(m.snapshot(online: false).creditLabel(for: p) == nil)
    #expect(m.snapshot().accountLabel(for: p).contains("Resets"))
    #expect(m.snapshot().accountLabel(for: p).contains("245 credits"))
    let saved = try JSONEncoder().encode(p)
    var restored = try JSONDecoder().decode(ProviderProfile.self, from: saved)
    #expect(restored.credits == p.credits)
    restored.email = "another@example.com"
    #expect(restored.credits == nil)
}

@MainActor @Test func newestPinLeadsAndLastUnpinRestoresList() {
    let m = MenuFixture()
    var state = AppPersistenceState.empty
    state.profiles = m.profiles
    let model = AppModel(preview: state)
    let first = m.profiles[0], second = m.profiles[1]
    model.toggleProfilePinned(first)
    model.toggleProfilePinned(second)
    #expect(model.pinnedProfileIDs == [second.id, first.id])
    #expect(m.snapshot().menuProfiles(pins: model.pinnedProfileIDs, pinnedOnly: false) == [second, first])
    model.toggleProfilePinned(first)
    #expect(m.snapshot().menuProfiles(pins: model.pinnedProfileIDs, pinnedOnly: true) == [second])
    model.toggleProfilePinned(second)
    #expect(m.snapshot().menuProfiles(pins: model.pinnedProfileIDs, pinnedOnly: true) == m.profiles)
    #expect(m.snapshot().menuProfiles(pins: [UUID()], pinnedOnly: true) == m.profiles)
}

@Test func creditPrecision() throws {
    let m = MenuFixture(), locale = Locale(identifier: "en_US")
    var profile = m.profiles[0]
    let raw = try #require(Decimal(string: "31869.1729919167", locale: locale))
    profile.credits = .amount(raw)
    #expect(m.snapshot().creditLabel(for: profile, style: .overview, locale: locale) == "31,869 credits")
    #expect(m.snapshot().creditLabel(for: profile, locale: locale) == "31,869.17 credits")
    #expect(profile.credits == .amount(raw))
    profile.credits = .amount(Decimal(1) / 1000)
    #expect(m.snapshot().creditLabel(for: profile, style: .compact, locale: locale) == "<0.01 cr")
    #expect(m.snapshot().creditLabel(for: profile, locale: Locale(identifier: "ru_RU")) == "<0,01 credits")
    profile.credits = .amount(0)
    #expect(m.snapshot().creditLabel(for: profile, locale: locale) == "0 credits")
    profile.credits = .amount(1)
    #expect(m.snapshot().creditLabel(for: profile, locale: locale) == "1 credit")
}

@Test func localResetAcrossMidnight() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 3 * 3600))
    let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 15)))
    #expect(DisplayFormatters.menuReset(now.addingTimeInterval(600), now: now, calendar: calendar) == "23:25")
    #expect(DisplayFormatters.menuReset(now.addingTimeInterval(3600), now: now, calendar: calendar) == "01.01 00:15")
}

@Test func resetTimeDoesNotRequirePercentage() {
    var m = MenuFixture()
    m.windows[0].state = .unknown
    m.windows[0].remainingPercent = nil
    m.windows[0].usedPercent = nil
    #expect(m.snapshot().indicator.text == "—")
    #expect(m.snapshot().indicator.reset == m.windows[0].resetsAt)
    #expect(m.snapshot(180).indicator.reset == nil)
    m.windows[0].resetsAt = nil
    #expect(m.snapshot().indicator.reset == nil)
}

@Test func planLabelPreservesCustomNames() {
    var m = MenuFixture()
    m.profiles[0].planType = "pro"
    m.profiles[1].planType = "business"
    #expect(m.snapshot().accountLabel(for: m.profiles[0]).contains("Pro"))
    #expect(m.profiles[1].planLabel == "Business")
    #expect(ProviderProfile.planLabel("  TISIT Plus  ") == "TISIT Plus")
    #expect(ProviderProfile.planLabel("unknown") == nil)
    #expect(ProviderProfile.planLabel(nil) == nil)
}

@Test func menuShowsLoginForDefaultProfilesAndKeepsAliases() {
    var m = MenuFixture()
    let defaultName = Provider.codex.defaultProfileName
    m.profiles[0].displayName = defaultName
    m.profiles[1].displayName = defaultName
    let initial = m.snapshot()
    #expect(initial.accessibility.hasPrefix("Ligents, Personal,"))
    #expect(initial.accountLabel(for: m.profiles[1]).hasPrefix("TISIT,"))
    m.profiles[0].email = "team+mac@example.org"
    m.profiles[1].email = "other@example.com"
    #expect(m.profiles[0].menuName(among: m.profiles) == "team+mac")
    m.profiles[1].email = "team+mac@example.com"
    #expect(m.profiles[0].menuName(among: m.profiles) == "team+mac@example.org")
    #expect(m.profiles[1].menuName(among: m.profiles) == "team+mac@example.com")
    m.profiles[0].displayName = "Personal Mac"
    #expect(m.profiles[0].menuName(among: m.profiles) == "Personal Mac")
    m.profiles[1].email = nil
    #expect(m.profiles[1].menuName(among: m.profiles) == defaultName)
}
