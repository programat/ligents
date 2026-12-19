import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        UNUserNotificationCenter.current().delegate = NotificationCenterDelegate.shared
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { @MainActor in
            AppActivationCenter.shared.handleDidBecomeActive()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        URLCallbackCenter.shared.handle(urls)
    }
}

@main
struct LigentsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @AppStorage(MenuBarState.preference) private var metric = MenuMetric.automatic

    var body: some Scene {
        let state = model.desktop.menuSnapshot(model.codexProfiles, model.usageWindows, preference: metric)
        MenuBarExtra {
            MenuBarDashboardView(model: model)
        } label: {
            Text(state.indicator.text)
                .monospacedDigit()
                .frame(width: 47)
                .accessibilityLabel(state.accessibility)
                .help(state.accessibility)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model)
        }
        .defaultSize(width: SettingsWindowMetrics.idealWidth, height: SettingsWindowMetrics.idealHeight)
        .windowResizability(.contentSize)
    }
}
