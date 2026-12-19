import Foundation
import Testing
@testable import Ligents

struct Fixture {
    var now = Date(timeIntervalSince1970: 1_800_000_000)

    func profile(_ name: String = "Personal") -> ProviderProfile {
        ProviderProfile(id: UUID(), provider: .codex, displayName: name, email: name + "@example.com",
                        planType: "Test", status: .active, connectionType: .codexManagedOAuth,
                        storageNamespace: UUID().uuidString, createdAt: now, updatedAt: now,
                        lastSuccessfulSyncAt: now, lastError: nil)
    }

    func window(_ p: ProviderProfile, _ amount: Double = 12, weekly: Bool = false) -> UsageWindow {
        UsageWindow(id: UUID(), profileId: p.id, providerWindowId: weekly ? "codex.secondary" : "codex.primary",
                    label: "codex", kind: weekly ? .weekly : .session, usedPercent: 100 - amount,
                    remainingPercent: amount, resetsAt: now.addingTimeInterval(600), state: .ok,
                    observedAt: now, rawPayloadRef: nil)
    }

    func withDirectory(_ run: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        try run(folder)
    }
}

@Test func isolatedFixtures() throws {
    let f = Fixture()
    try f.withDirectory { folder in
        let reply = folder.appendingPathComponent("fixture.json")
        let original = f.window(f.profile())
        try JSONEncoder().encode(original).write(to: reply)
        let copy = try JSONDecoder().decode(UsageWindow.self, from: Data(contentsOf: reply))
        #expect(copy.observedAt == f.now)
    }
}
