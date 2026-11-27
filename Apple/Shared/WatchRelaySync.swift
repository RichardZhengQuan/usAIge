import Foundation
import Security

struct WatchRelayCredentialStore: Sendable {
    private let lockURL = AppGroup.snapshotURL()

    func load() throws -> [WatchRelayCredential] {
        try CoordinatedFile.write(at: lockURL) { _ in try loadLocked() }
    }

    func save(_ credentials: [WatchRelayCredential]) throws {
        try CoordinatedFile.write(at: lockURL) { _ in
            _ = try loadLocked()
            try saveLocked(credentials)
        }
    }

    func discard(_ rejected: Set<WatchRelayCredential>) throws {
        guard !rejected.isEmpty else { return }
        try CoordinatedFile.write(at: lockURL) { _ in
            let current = try loadLocked()
            let kept = current.filter { !rejected.contains($0) }
            if current.count != kept.count { try saveLocked(kept) }
        }
    }

    private func loadLocked() throws -> [WatchRelayCredential] {
        if let shared = try item(in: AppGroup.identifier) { return shared.credentials }
        // An unscoped query searches every group this process can access. Only
        // delete the exact old group returned by Keychain after the copy succeeds.
        guard let legacy = try item(in: nil) else { return [] }
        if legacy.group != AppGroup.identifier {
            try saveLocked(legacy.credentials)
            let status = SecItemDelete(query(group: legacy.group) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw WatchRelayCredentialStoreError.keychain(status)
            }
        }
        return legacy.credentials
    }

    private func item(in group: String?) throws -> (group: String, credentials: [WatchRelayCredential])? {
        var search = query(group: group)
        search[kSecReturnData as String] = true
        search[kSecReturnAttributes as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let item = result as? [String: Any],
              let data = item[kSecValueData as String] as? Data,
              let group = item[kSecAttrAccessGroup as String] as? String else {
            throw WatchRelayCredentialStoreError.keychain(status)
        }
        return (group, try WatchRelayCredentialCodec.decode(data))
    }

    private func saveLocked(_ credentials: [WatchRelayCredential]) throws {
        let search = query(group: AppGroup.identifier)
        let values: [String: Any] = [
            kSecValueData as String: try WatchRelayCredentialCodec.encode(credentials),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(search as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(search.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw WatchRelayCredentialStoreError.keychain(status) }
    }

    private func query(group: String?) -> [String: Any] {
        var result: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.richardq.usaige.watch.relay",
            kSecAttrAccount as String: "cellular-credentials",
        ]
        result[kSecAttrAccessGroup as String] = group
        return result
    }
}

enum WatchRelaySync {
    static func refresh(
        _ credentials: [WatchRelayCredential], cache: WatchSnapshotFileStore,
        store: WatchRelayCredentialStore, client: WatchRelayClient = .shared
    ) async throws -> (WatchDirectSyncResult, WatchUsageSnapshotEnvelope?) {
        let result = await client.fetch(credentials: credentials)
        try store.discard(Set(credentials.filter { result.revokedChannelIDs.contains($0.channelID) }))
        guard !result.serverDates.isEmpty else { return (result, nil) }
        let update = WatchUsageSnapshotEnvelope(generatedAt: Date(), tools: result.tools, sourceVersions: result.serverDates)
        return (result, try cache.save(update, partial: true))
    }
}

private enum WatchRelayCredentialStoreError: Error {
    case keychain(OSStatus)
}

struct WatchDirectSyncResult: Sendable {
    let tools: [WatchToolQuotaSnapshot]
    let serverDates: [String: Date]
    /// Channels whose credential the relay rejected outright.
    let revokedChannelIDs: Set<UUID>
    let failedCount: Int
    let errorMessage: String?
}

struct WatchRelayClient: Sendable {
    private static let baseURL = URL(string: "https://pmrichq.com/project/usaige/api/v1/")!
    private static let maximumResponseBytes = 1_048_576
    private let session: URLSession

    static let shared = Self(timeout: 20)
    static let complication = Self(timeout: 8)

    init(timeout: TimeInterval) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        session = URLSession(
            configuration: configuration,
            delegate: WatchRelaySessionDelegate(),
            delegateQueue: nil
        )
    }

    func fetch(credentials: [WatchRelayCredential]) async -> WatchDirectSyncResult {
        var tools: [WatchToolQuotaSnapshot] = []
        var serverDates: [String: Date] = [:]
        var revoked: Set<UUID> = []
        var failures = 0
        var lastError: String?
        // Every Mac at once: a sleeping Mac costs one timeout, not one per
        // Mac, which keeps the fetch inside the Watch's background budget.
        let outcomes = await withTaskGroup(of: (UUID, Result<SourceSnapshot, Error>).self) { group in
            for credential in credentials {
                group.addTask {
                    do { return (credential.channelID, .success(try await self.fetch(credential: credential))) }
                    catch { return (credential.channelID, .failure(error)) }
                }
            }
            var collected: [(UUID, Result<SourceSnapshot, Error>)] = []
            for await outcome in group { collected.append(outcome) }
            return collected
        }
        for credential in credentials {
            guard let outcome = outcomes.first(where: { $0.0 == credential.channelID }) else { continue }
            switch outcome.1 {
            case let .success(fetched):
                tools.append(contentsOf: fetched.tools)
                serverDates[credential.channelID.uuidString.lowercased()] = fetched.serverReceivedAt
            case let .failure(error):
                failures += 1
                lastError = error.localizedDescription
                if case WatchRelayClientError.unauthorized = error {
                    revoked.insert(credential.channelID)
                }
            }
        }
        return WatchDirectSyncResult(
            tools: tools,
            serverDates: serverDates,
            revokedChannelIDs: revoked,
            failedCount: failures,
            errorMessage: lastError
        )
    }

    private struct SourceSnapshot: Sendable {
        let tools: [WatchToolQuotaSnapshot]
        let serverReceivedAt: Date
    }

    private func fetch(credential: WatchRelayCredential) async throws -> SourceSnapshot {
        let url = Self.baseURL.appending(
            path: "channels/\(credential.channelID.uuidString.lowercased())/snapshot"
        )
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credential.readToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Stream the body under a hard cap, as the iPhone client does; a Watch
        // extension's memory budget is far too small to buffer an arbitrary
        // response.
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw WatchRelayClientError.requestFailed }
        if http.statusCode == 401 { throw WatchRelayClientError.unauthorized }
        guard (200..<300).contains(http.statusCode),
              http.expectedContentLength <= Int64(Self.maximumResponseBytes) else {
            throw WatchRelayClientError.requestFailed
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < Self.maximumResponseBytes else { throw WatchRelayClientError.requestFailed }
            data.append(byte)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601WithOptionalFractionalSeconds
        let envelope = try decoder.decode(WatchRelayEnvelope.self, from: data)
        let tools = envelope.snapshot.tools.map { tool in
            WatchToolQuotaSnapshot(
                id: "\(credential.channelID.uuidString.lowercased()):\(tool.id)",
                displayName: tool.name,
                sourceID: credential.channelID.uuidString.lowercased(),
                sourceName: envelope.macName,
                serverUpdatedAt: envelope.serverReceivedAt,
                sourceUpdatedAt: envelope.snapshot.generatedAt,
                receivedAt: Date(),
                limits: tool.limits.map { limit in
                    WatchQuotaSnapshot(
                        id: limit.id,
                        displayName: limit.name,
                        primary: limit.primary.watchSnapshot,
                        secondary: limit.secondary?.watchSnapshot,
                        planType: limit.planType
                    )
                },
                sessionStatus: tool.sessionStatus.map {
                    WatchSessionStatus(phase: $0.phase, updatedAt: $0.updatedAt)
                },
                symbolName: tool.symbolName,
                availableResetCount: tool.resetCredits?.availableCount,
                resetCreditExpiresAt: tool.resetCredits?.expiresAt
            )
        }
        return SourceSnapshot(tools: tools, serverReceivedAt: envelope.serverReceivedAt)
    }
}

private final class WatchRelaySessionDelegate: NSObject,
    URLSessionTaskDelegate,
    @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private enum WatchRelayClientError: LocalizedError {
    case requestFailed
    case unauthorized
    var errorDescription: String? {
        switch self {
        case .requestFailed: "The usAIge server could not be reached."
        case .unauthorized: "This Mac was unpaired. Open usAIge on the iPhone to pair again."
        }
    }
}

private struct WatchRelayEnvelope: Decodable {
    let serverReceivedAt: Date
    let macName: String
    let snapshot: WatchRelaySnapshotDocument
}

private struct WatchRelaySnapshotDocument: Decodable {
    let generatedAt: Date
    let tools: [WatchRelayToolDocument]
}

private struct WatchRelayToolDocument: Decodable {
    let id: String
    let name: String
    let symbolName: String
    let limits: [WatchRelayLimitDocument]
    let sessionStatus: WatchRelaySessionStatusDocument?
    let resetCredits: WatchRelayResetCreditsDocument?
}

private struct WatchRelayResetCreditsDocument: Decodable {
    let availableCount: Int
    let expiresAt: Date?
}

private struct WatchRelaySessionStatusDocument: Decodable {
    let phase: WatchSessionPhase
    let updatedAt: Date
}

private struct WatchRelayLimitDocument: Decodable {
    let id: String
    let name: String
    let planType: String?
    let primary: WatchRelayWindowDocument
    let secondary: WatchRelayWindowDocument?
}

private struct WatchRelayWindowDocument: Decodable {
    let remainingPercent: Double
    let resetAt: Date?
    let windowDurationMinutes: Int?

    var watchSnapshot: WatchQuotaWindowSnapshot {
        WatchQuotaWindowSnapshot(
            remainingPercent: remainingPercent,
            resetAt: resetAt,
            windowDurationSeconds: windowDurationMinutes.map { $0 * 60 }
        )
    }
}
