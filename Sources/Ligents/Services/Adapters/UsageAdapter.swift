import Foundation

struct UsageReport {
    let windows: [UsageWindow]
    let credits: CreditBalance?
    let planType: String?
}

@MainActor
protocol UsageAdapter {
    var provider: Provider { get }

    func bootstrap(profile: ProviderProfile, storage: ProfileStoragePaths) async throws
    func refreshIdentity(profile: ProviderProfile, storage: ProfileStoragePaths) async throws -> IdentityState
    func refreshUsage(profile: ProviderProfile, storage: ProfileStoragePaths) async throws -> UsageReport
    func subscribe(profile: ProviderProfile, storage: ProfileStoragePaths) async throws
    func disconnect(profile: ProviderProfile, storage: ProfileStoragePaths) async throws
}
