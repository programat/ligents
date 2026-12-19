import SwiftUI
import Testing
@testable import Ligents

@MainActor @Test func settingsCompatibility() throws {
    let f = Fixture()
    var profile = f.profile()
    profile.planType = "pro"
    var prior = AppPersistenceState.empty
    prior.profiles = [profile]
    prior.pinnedProfileIDs = [profile.id]
    prior.usageWindows = [f.window(profile)]
    prior.pingSettings = [.makeDefault(for: profile.id, enabled: true)]
    prior.agentProxySettings.mode = .http
    prior.agentProxySettings.host = "localhost"
    prior.agentProxySettings.port = 8765
    prior.alertRules = [AlertRule(id: UUID(), profileId: profile.id, windowKind: .weekly,
                                  triggerType: .onExhausted, soundName: "Default", enabled: true)]
    let data = try JSONEncoder().encode(prior)
    #expect(!String(decoding: data, as: UTF8.self).contains("durationMinutes"))
    let state = try JSONDecoder().decode(AppPersistenceState.self, from: data)
    let model = AppModel(preview: state)
    model.launchAtLoginState = .init(status: .enabled)
    #expect(model.desktop.snapshot(state.profiles, state.usageWindows, metric: .session).active == nil)
    #expect(SettingsSection.allCases.map(\.title) == ["Profiles", "System", "Notifications", "Readiness", "Network", "Diagnostics"])
    if let directory = ProcessInfo.processInfo.environment["LIGENTS_RENDER_DIR"] {
        for section in SettingsSection.allCases {
            let defaults = try #require(UserDefaults(suiteName: "test." + UUID().uuidString))
            defaults.set(section.rawValue, forKey: "settings.selection")
            for theme in [ColorScheme.light, .dark] {
                let size = CGSize(width: SettingsWindowMetrics.minWidth, height: SettingsWindowMetrics.minHeight)
                let view = SettingsView(model: model).frame(width: size.width, height: size.height)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, theme).defaultAppStorage(defaults)
                let host = NSHostingView(rootView: view)
                let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                                      styleMask: [.titled, .closable], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: theme == .dark ? .darkAqua : .aqua)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                #expect(window.toolbar == nil)
                let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: image)
                let png = try #require(image.representation(using: .png, properties: [:]))
                let suffix = theme == .dark ? "-dark.png" : ".png"
                try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(section.rawValue + suffix))
            }
            defaults.removeObject(forKey: "settings.selection")
        }
    }
    #expect(model.alertRules == prior.alertRules)
    #expect(model.pingSettings == prior.pingSettings)
    #expect(model.agentProxySettings == prior.agentProxySettings)
    #expect(model.launchAtLoginState.status == .enabled)
    #expect(model.pinnedProfileIDs.contains(profile.id))
}

@MainActor @Test func renderExpandedSettings() throws {
    guard let directory = ProcessInfo.processInfo.environment["LIGENTS_RENDER_DIR"] else { return }
    let f = Fixture(now: .now)
    var profile = f.profile()
    profile.planType = "Pro"
    var prior = AppPersistenceState.empty
    profile.displayName = "Codex Profile"
    profile.email = "personal+main@example.com"
    var hourly = f.profile("Codex Profile")
    hourly.email = "work.account.with.a.very.long.login.for.a.small.settings.window@example.org"
    prior.profiles = [profile, hourly]
    var hour = f.window(hourly)
    hour.durationMinutes = 60
    prior.usageWindows = [f.window(profile, weekly: true), hour, f.window(hourly, weekly: true)]
    prior.pingSettings = [.makeDefault(for: profile.id, enabled: true)]
    prior.alertRules = prior.profiles.flatMap { p in
        [UsageWindowKind.weekly, .session].map { kind in
            AlertRule(id: UUID(), profileId: p.id, windowKind: kind,
                      triggerType: .onRestored, soundName: kind == .weekly ? "Glass" : "Funk", enabled: true)
        }
    }
    let demo = DesktopSession(connection: TestConnection(),
                              savedProfiles: SavedProfiles(root: URL(fileURLWithPath: directory)))
    let model = AppModel(preview: prior, desktop: demo)
    let firstRule = try #require(prior.alertRules.first)
    let pages = [
        "setup": AnyView(PingSuggestionSheet(model: model, profiles: prior.profiles)),
        "editRule": AnyView(EditAlertRuleSheet(model: model, rule: firstRule)),
        "editProfile": AnyView(EditProfileSheet(model: model, profile: profile)),
        "addProfile": AnyView(AddProfileSheet(model: model)),
        "rules": AnyView(NotificationsSettingsView(model: model, expandedProfileIDs: [profile.id, hourly.id])),
        "schedule": AnyView(PingSettingsView(model: model, selection: .constant(.pings), expandedProfileIDs: [profile.id])),
        "expanded": AnyView(ProfilesSettingsView(model: model, expandedProfileIDs: [profile.id]))
    ]
    for (name, page) in pages {
        let size = CGSize(width: 519, height: SettingsWindowMetrics.minHeight)
        let view = page.frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        let png = try #require(image.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"))
    }
}

@MainActor @Test func onlyReportedLimitsOfferAlerts() {
    let f = Fixture()
    let profile = f.profile()
    var session = f.window(profile)
    session.durationMinutes = 300
    let week = f.window(profile, weekly: true)
    var state = AppPersistenceState.empty
    state.profiles = [profile]
    state.alertRules = [UsageWindowKind.session, .weekly].map { kind in
        AlertRule(id: UUID(), profileId: profile.id, windowKind: kind,
                  triggerType: .onRestored, soundName: "Funk", enabled: kind == .weekly)
    }
    let model = AppModel(preview: state)
    #expect(model.availableAlerts(for: profile.id).isEmpty)
    model.usageWindows = [session, week]
    #expect(model.availableAlerts(for: profile.id).map(\.windowLabel) == ["5h", "Week"])
    var extra = session
    extra.providerWindowId = "other.primary"
    model.usageWindows = UsageWindowRefreshMerger.merge(
        refreshedWindows: [week, extra], previousWindows: [session, week], now: f.now
    ).displayWindows
    #expect(model.availableAlerts(for: profile.id).map(\.rule) == [state.alertRules[1]])
    session.durationMinutes = 60
    model.usageWindows = [session, week]
    #expect(model.availableAlerts(for: profile.id).map(\.windowLabel) == ["1h", "Week"])
    #expect(model.availableAlerts(for: profile.id).map(\.rule) == state.alertRules)
}

@Test func missingShortLimitCannotSendOrRestoreAlerts() {
    let f = Fixture(now: .now)
    let p = f.profile()
    let week = f.window(p, weekly: true)
    var emptyWeek = week
    emptyWeek.state = .exhausted
    var stale = f.window(p, 0)
    stale.state = .stale
    var extra = stale
    extra.providerWindowId = "other.primary"
    let evaluator = NotificationRuleEvaluator()
    let weeklyRule = AlertRule(id: UUID(), profileId: p.id, windowKind: .weekly,
                               triggerType: .onRestored, soundName: "Glass", enabled: true)
    let prior = NotificationDedupState(profileId: p.id, windowKind: .session, lastState: .exhausted)
    for trigger in AlertTriggerType.allCases {
        let rule = AlertRule(id: UUID(), profileId: p.id, windowKind: .session, triggerType: trigger,
                             thresholdPercent: 20, minutesBeforeReset: 15, soundName: "Funk", enabled: true)
        extra.state = trigger == .onExhausted ? .exhausted : .ok
        let result = evaluator.evaluate(profile: p, previousWindows: [emptyWeek],
            newWindows: [week, extra, stale, f.window(f.profile(), 0)], rules: [rule, weeklyRule],
            existingDedupStates: trigger == .onRestored ? [prior] : [])
        #expect(result.events.map(\.windowKind) == [.weekly])
        #expect(result.dedupStates.map(\.windowKind) == [.weekly])
    }
}

@Test func shortLimitAlertsUseReportedDuration() {
    let f = Fixture(now: .now)
    var profile = f.profile()
    let rule = AlertRule(id: UUID(), profileId: profile.id, windowKind: .session,
                         triggerType: .onRestored, soundName: "Funk", enabled: true)
    for minutes in [60, 300] {
        var window = f.window(profile)
        window.durationMinutes = Double(minutes)
        var previous = window
        previous.state = .exhausted
        let result = NotificationRuleEvaluator().evaluate(profile: profile, previousWindows: [previous],
            newWindows: [window], rules: [rule], existingDedupStates: [])
        #expect(result.events.count == 1)
        #expect(result.events.first?.body.hasPrefix("\(minutes / 60)h ") == true)
    }
    profile.status = .authRequired
    let cached = f.window(profile)
    var previous = cached
    previous.state = .exhausted
    let result = NotificationRuleEvaluator().evaluate(profile: profile, previousWindows: [previous],
        newWindows: [cached], rules: [rule], existingDedupStates: [])
    #expect(result.events.isEmpty)
}

@Test func notificationNamesDistinguishProfiles() {
    let f = Fixture()
    var home = f.profile("Codex Profile"), work = f.profile("Codex Profile")
    home.email = "  alex+home@example.com  "
    work.email = "alex@example.org"
    #expect(home.notificationName(among: [home, work]) == "alex+home")
    #expect(work.notificationName(among: [home, work]) == "alex")
    home.email = "Alex@example.com"
    #expect(home.notificationName(among: [home, work]) == "Alex@example.com")
    #expect(work.notificationName(among: [home, work]) == "alex@example.org")
    work.email = home.email
    #expect(home.notificationName(among: [home, work]) != work.notificationName(among: [home, work]))
    work.email = "  "
    home.email = nil
    #expect(home.notificationName(among: [home, work]) != work.notificationName(among: [home, work]))
    home.displayName = "Personal"
    #expect(home.notificationName(among: [home, work]) == "Personal")
}

@Test func everyLimitBannerUsesNotificationName() throws {
    let f = Fixture(now: .now)
    var p = f.profile("Codex Profile")
    p.email = "studio@example.org"
    var other = f.profile("Codex Profile")
    other.email = "studio@example.com"
    for profiles in [[p], [p, other]] {
        for trigger in AlertTriggerType.allCases {
            let rule = AlertRule(id: UUID(), profileId: p.id, windowKind: .weekly, triggerType: trigger,
                                 thresholdPercent: 20, minutesBeforeReset: 15, soundName: "Glass", enabled: true)
            var now = f.window(p, 10, weekly: true)
            if trigger == .onExhausted { now.state = .exhausted }
            var previous = f.window(p, 50, weekly: true)
            previous.resetsAt = f.now.addingTimeInterval(3600)
            if trigger == .onRestored { previous.state = .exhausted }
            let evaluation = NotificationRuleEvaluator().evaluate(
                profile: p, profiles: profiles, previousWindows: [previous], newWindows: [now],
                rules: [rule], existingDedupStates: [])
            let event = try #require(evaluation.events.first)
            let login = profiles.count == 1 ? "studio" : "studio@example.org"
            #expect(event.profileName == login)
            #expect(event.title.hasPrefix(login + " "))
            #expect(event.profileId == p.id)
        }
    }
}
