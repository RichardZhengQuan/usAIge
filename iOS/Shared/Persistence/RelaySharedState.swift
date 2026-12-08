import Foundation

public struct RelayConnectionStore: Sendable {
    public let storageURL: URL
    let legacyURL: URL?

    public init(fileURL: URL? = nil, legacyURL: URL? = nil) {
        let filename = "relay-connection.json"
        storageURL = fileURL ?? SharedQuotaCache().storageURL.deletingLastPathComponent().appendingPathComponent(filename)
        self.legacyURL = legacyURL ?? (fileURL == nil ? JSONFileStorage.applicationSupportDirectory().appendingPathComponent(filename) : nil)
    }

    public func load() throws -> [RelayConnectionState] {
        if FileManager.default.fileExists(atPath: storageURL.path) {
            return try read(at: storageURL)
        }
        return try CoordinatedFile.write(at: storageURL) { try read(at: $0) }
    }

    // Call with the writer lock when the destination may need migration.
    fileprivate func read(at url: URL) throws -> [RelayConnectionState] {
        let files = FileManager.default
        if !files.fileExists(atPath: url.path) {
            guard let legacyURL, legacyURL != url, files.fileExists(atPath: legacyURL.path) else { return [] }
            try files.copyItem(at: legacyURL, to: url)
        }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601WithOptionalFractionalSeconds
        if let states = try? decoder.decode([RelayConnectionState].self, from: data) { return states }
        return [RelayConnectionState(connection: try decoder.decode(RelayConnection.self, from: data))]
    }

    public func save(_ values: [RelayConnectionState]) throws {
        _ = try RelaySharedState(connectionStore: self).write(values, membership: .authoritative)
    }

    public func delete() throws { try save([]) }
}

struct RelaySharedState: Sendable {
    enum Membership { case authoritative, existingOnly }

    let connectionStore: RelayConnectionStore
    let quotaURL: URL

    init(connectionStore: RelayConnectionStore = .init(), quotaURL: URL? = nil) {
        self.connectionStore = connectionStore
        self.quotaURL = quotaURL ?? connectionStore.storageURL.deletingLastPathComponent().appendingPathComponent("quota-cache.json")
    }

    static func merge(
        onDisk: [RelayConnectionState], incoming: [RelayConnectionState], membership: Membership
    ) -> [RelayConnectionState] {
        // The app owns the ordered list, phone pairing identity and widget device ID.
        let members = membership == .authoritative ? incoming : onDisk
        let updates = membership == .authoritative ? onDisk : incoming
        return members.map { member in
            guard let other = updates.first(where: {
                $0.connection.channelID == member.connection.channelID && $0.connection.deviceID == member.connection.deviceID
            }) else { return member }
            let memberVersion = (member.serverReceivedAt ?? .distantPast, member.cacheSavedAt ?? .distantPast)
            let otherVersion = (other.serverReceivedAt ?? .distantPast, other.cacheSavedAt ?? .distantPast)
            let newest = otherVersion > memberVersion ? other : member
            let failure = [member.lastFailedAt, other.lastFailedAt].compactMap { $0 }.max()
            return RelayConnectionState(
                connection: member.connection, snapshots: newest.snapshots,
                serverReceivedAt: newest.serverReceivedAt, cacheSavedAt: newest.cacheSavedAt,
                etag: newest.etag, widgetDeviceID: member.widgetDeviceID,
                lastFailedAt: failure.flatMap { $0 >= (newest.cacheSavedAt ?? .distantPast) ? $0 : nil }
            )
        }
    }

    func write(_ incoming: [RelayConnectionState], membership: Membership) throws -> [RelayConnectionState] {
        try CoordinatedFile.write(at: connectionStore.storageURL) { url in
            let onDisk = try connectionStore.read(at: url)
            let states = Self.merge(onDisk: onDisk, incoming: incoming, membership: membership)
            // A widget response may arrive after the last Mac was removed.
            if membership == .existingOnly && onDisk.isEmpty { return [] }
            let cache = Self.aggregate(states, now: Date())
            // Commit the canonical file last. If preparing the derived cache fails,
            // the phone can roll back a pairing without leaving it on disk.
            let previousCache = FileManager.default.fileExists(atPath: quotaURL.path) ? try Data(contentsOf: quotaURL) : nil
            try JSONFileStorage.save(cache, to: quotaURL, dateEncoding: .relayTimestamp)
            do {
                try JSONFileStorage.save(states, to: url, dateEncoding: .relayTimestamp)
            } catch {
                if let previousCache { try previousCache.write(to: quotaURL, options: .atomic) }
                else { try FileManager.default.removeItem(at: quotaURL) }
                throw error
            }
            return states
        }
    }

    func discardWidgetToken(_ rejected: String, for channelID: UUID, vault: any TokenVault = KeychainTokenVault.widget) throws {
        try CoordinatedFile.write(at: connectionStore.storageURL) { _ in
            if try vault.token(for: channelID) == rejected { try vault.deleteToken(for: channelID) }
        }
    }

    static func aggregate(_ states: [RelayConnectionState], now: Date) -> QuotaCacheState {
        let snapshots = states.flatMap { state in
            guard states.count > 1 else { return state.snapshots }
            return state.snapshots.map { snapshot in
                var labeled = snapshot
                labeled.toolName = "\(state.connection.macName) · \(snapshot.toolName)"
                return labeled
            }
        }
        let metadata = states.flatMap { state in
            Set(state.snapshots.map(\.toolID)).map { toolID in
                let success = RefreshScheduleMetadata(toolID: toolID).recordingSuccess(
                    at: state.cacheSavedAt ?? state.snapshots.map(\.updatedAt).min() ?? now,
                    refreshIntervalMinutes: 15
                )
                guard let failure = state.lastFailedAt else { return success }
                return success.recordingFailure(at: failure, retryDelay: 5 * 60)
            }
        }
        return QuotaCacheState(snapshots: snapshots, refreshMetadata: metadata, savedAt: now)
    }
}
