import Foundation

public enum WatchSessionPhase: String, Codable, Equatable, Hashable, Sendable {
    case idle
    case thinking
    case complete
    case needsInput
    case error
    case unknown

    public var label: String {
        switch self {
        case .idle: "Idle"
        case .thinking: "Thinking"
        case .complete: "Complete"
        case .needsInput: "Needs input"
        case .error: "Error"
        case .unknown: "Unknown"
        }
    }

    public var showsLight: Bool {
        switch self {
        case .thinking, .complete, .needsInput, .error: true
        case .idle, .unknown: false
        }
    }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .unknown
    }
}

public struct WatchSessionStatus: Codable, Equatable, Hashable, Sendable {
    public let phase: WatchSessionPhase
    public let updatedAt: Date

    public init(phase: WatchSessionPhase, updatedAt: Date) {
        self.phase = phase
        self.updatedAt = updatedAt
    }
}

public struct WatchQuotaWindowSnapshot: Codable, Hashable, Sendable {
    public let usedPercent: Double
    public let remainingPercent: Double
    public let resetAt: Date?
    public let windowDurationSeconds: Int?

    public init(remainingPercent: Double, resetAt: Date?, windowDurationSeconds: Int?) {
        let finite = remainingPercent.isFinite ? remainingPercent : 0
        let clamped = min(100, max(0, finite))
        self.usedPercent = 100 - clamped
        self.remainingPercent = clamped
        self.resetAt = resetAt
        self.windowDurationSeconds = windowDurationSeconds
    }
}

public struct WatchQuotaSnapshot: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let primary: WatchQuotaWindowSnapshot
    public let secondary: WatchQuotaWindowSnapshot?
    public let planType: String?

    public init(
        id: String,
        displayName: String,
        primary: WatchQuotaWindowSnapshot,
        secondary: WatchQuotaWindowSnapshot? = nil,
        planType: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.primary = primary
        self.secondary = secondary
        self.planType = planType
    }
}

public struct WatchToolQuotaSnapshot: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let sourceID: String?
    public let sourceName: String?
    public let serverUpdatedAt: Date?
    public let sourceUpdatedAt: Date
    public let receivedAt: Date
    public let limits: [WatchQuotaSnapshot]
    public let sessionStatus: WatchSessionStatus?
    public let symbolName: String?
    public let availableResetCount: Int?
    public let resetCreditExpiresAt: Date?

    public init(
        id: String,
        displayName: String,
        sourceID: String? = nil,
        sourceName: String? = nil,
        serverUpdatedAt: Date? = nil,
        sourceUpdatedAt: Date,
        receivedAt: Date,
        limits: [WatchQuotaSnapshot],
        sessionStatus: WatchSessionStatus? = nil,
        symbolName: String? = nil,
        availableResetCount: Int? = nil,
        resetCreditExpiresAt: Date? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.serverUpdatedAt = serverUpdatedAt
        self.sourceUpdatedAt = sourceUpdatedAt
        self.receivedAt = receivedAt
        self.limits = limits
        self.sessionStatus = sessionStatus
        self.symbolName = symbolName
        self.availableResetCount = availableResetCount
        self.resetCreditExpiresAt = resetCreditExpiresAt
    }
}

public struct WatchUsageSnapshotEnvelope: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let generatedAt: Date
    public let tools: [WatchToolQuotaSnapshot]
    /// Includes versions for successful snapshots containing zero tools.
    public let sourceVersions: [String: Date]?

    public init(
        schemaVersion: Int = WatchUsageSnapshotEnvelope.currentSchemaVersion,
        generatedAt: Date,
        tools: [WatchToolQuotaSnapshot],
        sourceVersions: [String: Date]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.tools = tools
        self.sourceVersions = sourceVersions
    }
}

extension WatchUsageSnapshotEnvelope {
    /// Direct fetches replace only successful sources. A phone sends its full membership.
    func merging(_ incoming: Self, partial: Bool) -> Self {
        let old = Dictionary(grouping: tools) { $0.sourceID?.lowercased() ?? "" }
        let new = Dictionary(grouping: incoming.tools) { $0.sourceID?.lowercased() ?? "" }
        let incomingIDs = Set(new.keys).union(incoming.sourceVersions?.keys.map { $0 } ?? [])
        let oldIDs = Set(old.keys).union(sourceVersions?.keys.map { $0 } ?? [])
        var replaced: Set<String> = []
        var versions = sourceVersions ?? [:]
        for id in oldIDs.union(incomingIDs) {
            let existing = old[id] ?? []
            let previousVersion = sourceVersions?[id] ?? existing.map { $0.serverUpdatedAt ?? $0.sourceUpdatedAt }.max()
            let previousReceipt = existing.map(\.receivedAt).max() ?? generatedAt
            if incomingIDs.contains(id) {
                let fetched = new[id] ?? []
                let version = incoming.sourceVersions?[id] ?? fetched.map { $0.serverUpdatedAt ?? $0.sourceUpdatedAt }.max() ?? incoming.generatedAt
                let receipt = fetched.map(\.receivedAt).max() ?? incoming.generatedAt
                if (version, receipt) >= (previousVersion ?? .distantPast, previousReceipt) {
                    replaced.insert(id)
                    versions[id] = version
                }
            } else if !partial, incoming.generatedAt >= previousReceipt {
                // A later, complete phone envelope removed this source.
                replaced.insert(id)
                versions[id] = incoming.generatedAt
            }
        }
        let retained = tools.filter { !replaced.contains($0.sourceID?.lowercased() ?? "") }
        let added = incoming.tools.filter { replaced.contains($0.sourceID?.lowercased() ?? "") }
        return Self(generatedAt: max(generatedAt, incoming.generatedAt), tools: retained + added, sourceVersions: versions)
    }
}

public enum WatchUsageSnapshotCodec {
    public enum CodecError: Error {
        case unsupportedSchemaVersion(Int)
    }

    public static func encode(_ envelope: WatchUsageSnapshotEnvelope) throws -> Data {
        guard envelope.schemaVersion == WatchUsageSnapshotEnvelope.currentSchemaVersion else {
            throw CodecError.unsupportedSchemaVersion(envelope.schemaVersion)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .relayTimestamp
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(envelope)
    }

    public static func decode(_ data: Data) throws -> WatchUsageSnapshotEnvelope {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601WithOptionalFractionalSeconds
        let envelope = try decoder.decode(WatchUsageSnapshotEnvelope.self, from: data)
        guard envelope.schemaVersion == WatchUsageSnapshotEnvelope.currentSchemaVersion else {
            throw CodecError.unsupportedSchemaVersion(envelope.schemaVersion)
        }
        return envelope
    }
}

public struct WatchRelayCredential: Codable, Hashable, Sendable {
    public let channelID: UUID
    public let deviceID: UUID
    public let macName: String
    public let readToken: String

    public init(channelID: UUID, deviceID: UUID, macName: String, readToken: String) {
        self.channelID = channelID
        self.deviceID = deviceID
        self.macName = macName
        self.readToken = readToken
    }
}

public enum WatchRelayCredentialCodec {
    public static func encode(_ credentials: [WatchRelayCredential]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(credentials)
    }

    public static func decode(_ data: Data) throws -> [WatchRelayCredential] {
        try JSONDecoder().decode([WatchRelayCredential].self, from: data)
    }
}

public enum WatchMessageKey {
    public static let command = "command"
    public static let refresh = "refresh"
    public static let provisionCellular = "provisionCellular"
    public static let snapshot = "snapshot"
    public static let installationID = "installationID"
    public static let relayCredentials = "relayCredentials"
}

extension JSONEncoder.DateEncodingStrategy {
    // Relay versions can be only milliseconds apart.
    static var relayTimestamp: Self {
        .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.ISO8601Format(.init(includingFractionalSeconds: true)))
        }
    }
}

public extension JSONDecoder.DateDecodingStrategy {
    /// ISO 8601 with or without fractional seconds. The relay server stamps
    /// times with JavaScript's `toISOString()` (`…T12:00:00.123Z`), which the
    /// plain `.iso8601` strategy rejects on older OS releases such as
    /// watchOS 10.
    static var iso8601WithOptionalFractionalSeconds: Self {
        .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = ISO8601DateParsing.date(from: text) { return date }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected an ISO 8601 date, got \(text)"
            )
        }
    }
}

public enum ISO8601DateParsing {
    public static func date(from text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        return ISO8601DateFormatter().date(from: text)
    }
}
