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
