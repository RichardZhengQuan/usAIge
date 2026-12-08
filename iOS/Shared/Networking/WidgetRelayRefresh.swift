import CryptoKit
import Foundation
import OSLog

struct WidgetRelayRefresh: Sendable {
    static let logger = Logger(subsystem: "com.richardq.usaige", category: "WidgetRefresh")
    let sharedState: RelaySharedState
    let client: RelayClient
    let vault: any TokenVault

    init(sharedState: RelaySharedState = .init(), client: RelayClient = .init(), vault: any TokenVault = KeychainTokenVault.widget) {
        self.sharedState = sharedState
        self.client = client
        self.vault = vault
    }

    func refreshIfNeeded(at now: Date = Date()) async {
        do {
            let stale = try sharedState.connectionStore.load().filter { $0.needsWidgetRefresh(at: now) }
            guard !stale.isEmpty else { return }
            let updates = await withTaskGroup(of: RelayConnectionState?.self) { group in
                for state in stale {
                    group.addTask { await refresh(state) }
                }
                var results: [RelayConnectionState] = []
                for await result in group {
                    if let result { results.append(result) }
                }
                return results
            }
            guard !updates.isEmpty else { return }
            _ = try sharedState.write(updates, membership: .existingOnly)
            Self.logger.info("Saved widget refresh for \(updates.count) Mac(s)")
        } catch {
            Self.logger.error("Widget cache refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func refresh(_ state: RelayConnectionState) async -> RelayConnectionState? {
        guard let connection = state.widgetConnection else { return nil }
        do {
            guard let token = try vault.token(for: connection.channelID) else { return nil }
            do {
                let result = try await client.fetch(connection: connection, token: token, etag: state.etag, timeout: 8)
                return state.recording(result, at: Date())
            } catch RelayClientError.unauthorized {
                try sharedState.discardWidgetToken(token, for: connection.channelID, vault: vault)
                throw RelayClientError.unauthorized
            }
        } catch {
            Self.logger.error("Widget snapshot fetch failed: \(String(describing: type(of: error)), privacy: .public)")
            var failed = state
            failed.lastFailedAt = Date()
            return failed
        }
    }
}

@available(iOS 26, *)
enum WidgetPushRegistration {
    private static let tokenKey = "usAIge.widget.pushToken"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: SharedAppGroup.identifier) }

    static func save(_ token: Data) {
        defaults?.set(token.map { String(format: "%02x", $0) }.joined(), forKey: tokenKey)
    }

    static func registerAll() async {
        guard defaults?.string(forKey: tokenKey) != nil,
              let states = try? RelayConnectionStore().load() else { return }
        await withTaskGroup(of: Void.self) { group in
            for connection in states.compactMap(\.widgetConnection) {
                group.addTask { await register(for: connection) }
            }
        }
    }

    static func register(for connection: RelayConnection, client: RelayClient = .init()) async {
        guard let defaults, let token = defaults.string(forKey: tokenKey) else { return }
        let registeredKey = "usAIge.widget.registered.\(connection.deviceID.uuidString)"
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        do {
            guard let reader = try KeychainTokenVault.widget.token(for: connection.channelID) else { return }
            // Re-provisioning rotates the bearer on the same device row. A receipt for
            // its previous credential cannot acknowledge the replacement, even after a crash.
            let receipt = SHA256.hash(data: Data("\(reader)\n\(token)".utf8))
                .map { String(format: "%02x", $0) }.joined()
            guard defaults.string(forKey: registeredKey) != receipt else { return }
            do {
                try await client.registerAPNs(connection: connection, token: reader, apnsToken: token,
                                              environment: environment, sessionNotificationsEnabled: false, pushType: .widgets)
            } catch RelayClientError.unauthorized {
                try RelaySharedState().discardWidgetToken(reader, for: connection.channelID)
                throw RelayClientError.unauthorized
            }
            defaults.set(receipt, forKey: registeredKey)
            // A second process may have received a rotation while this PUT was in flight.
            if token != defaults.string(forKey: tokenKey) {
                await register(for: connection, client: client)
            }
        } catch {
            WidgetRelayRefresh.logger.error("Widget push registration failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }
}
