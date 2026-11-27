import Foundation
import XCTest
@testable import usAIge_iOS

final class RelaySharedStateTests: XCTestCase {
    private let mac = RelayConnection(channelID: UUID(), deviceID: UUID(), macName: "Studio")
    private let other = RelayConnection(channelID: UUID(), deviceID: UUID(), macName: "Laptop")
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(_ connection: RelayConnection, version: Double, saved: Double) -> RelayConnectionState {
        let tool = RelayClient.scopedToolUUID(channelID: connection.channelID, toolID: "claude")
        let snapshot = QuotaSnapshot(
            id: QuotaSnapshot.stableID(toolID: tool, limitID: "day"), limitID: "day", toolID: tool,
            toolName: "Claude", displayName: "Daily", remainingPercent: version, resetAt: nil, updatedAt: epoch
        )
        return RelayConnectionState(connection: connection, snapshots: [snapshot], serverReceivedAt: epoch.addingTimeInterval(version),
                                    cacheSavedAt: epoch.addingTimeInterval(saved), etag: "\(version)")
    }

    func testMergeUsesServerVersionThenCacheTimeAndKeepsMembership() {
        let old = state(mac, version: 1, saved: 100)
        let new = state(mac, version: 2, saved: 4)
        let otherState = state(other, version: 3, saved: 4)
        XCTAssertEqual(RelaySharedState.merge(onDisk: [old], incoming: [otherState, new], membership: .existingOnly), [new])
        XCTAssertEqual(RelaySharedState.merge(onDisk: [old, otherState], incoming: [new], membership: .existingOnly), [new, otherState])
        XCTAssertEqual(RelaySharedState.merge(onDisk: [new, otherState], incoming: [old], membership: .authoritative), [new])
        let revalidated = state(mac, version: 2, saved: 5)
        XCTAssertEqual(RelaySharedState.merge(onDisk: [new], incoming: [revalidated], membership: .existingOnly), [revalidated])
        XCTAssertEqual(RelaySharedState.merge(onDisk: [new], incoming: [otherState], membership: .authoritative), [otherState])
    }

    func testFailureTravelsAcrossWritersAndClearsOnlyOnSuccess() {
        let success = state(mac, version: 1, saved: 2)
        var failed = success
        failed.lastFailedAt = epoch.addingTimeInterval(4)
        let merged = RelaySharedState.merge(onDisk: [failed], incoming: [success], membership: .authoritative)
        XCTAssertTrue(merged[0].needsWidgetRefresh(at: epoch.addingTimeInterval(5)))
        XCTAssertEqual(RelaySharedState.aggregate(merged, now: epoch).refreshMetadata.first?.lastAttemptAt, failed.lastFailedAt)
        let retried = success.recording(nil, at: epoch.addingTimeInterval(6))
        XCTAssertEqual(RelaySharedState.merge(onDisk: [failed], incoming: [retried], membership: .existingOnly), [retried])
        XCTAssertFalse(retried.needsWidgetRefresh(at: epoch.addingTimeInterval(905)))
        XCTAssertTrue(retried.needsWidgetRefresh(at: epoch.addingTimeInterval(906)))
    }

    func testExistingOnlyCannotRestoreAnOldPairingOrWidgetIdentity() {
        var paired = state(mac, version: 1, saved: 2)
        paired.widgetDeviceID = UUID()
        var update = state(mac, version: 3, saved: 4)
        update.widgetDeviceID = UUID()
        let result = RelaySharedState.merge(onDisk: [paired], incoming: [update], membership: .existingOnly)
        XCTAssertEqual(result[0].widgetDeviceID, paired.widgetDeviceID)
        let replacement = RelayConnection(channelID: mac.channelID, deviceID: UUID(), macName: "Paired again")
        let newPair = RelayConnectionState(connection: replacement)
        XCTAssertEqual(RelaySharedState.merge(onDisk: [newPair], incoming: [update], membership: .existingOnly), [newPair])
    }

    func testOneAndMultipleMacCachesKeepLimitIdentityValuesAndSchedule() {
        let first = state(mac, version: 42, saved: 100)
        let second = state(other, version: 77, saved: 110)
        XCTAssertEqual(RelaySharedState.aggregate([first], now: epoch).snapshots, first.snapshots)
        let cache = RelaySharedState.aggregate([first, second], now: epoch)
        let source = first.snapshots + second.snapshots
        XCTAssertEqual(cache.snapshots.map(\.toolName), ["Studio · Claude", "Laptop · Claude"])
        XCTAssertEqual(cache.snapshots.map(\.id), source.map(\.id))
        XCTAssertEqual(cache.snapshots.map(\.remainingPercent), [42, 77])
        XCTAssertEqual(cache.metadata(for: source[1].toolID)?.nextRefreshAt, epoch.addingTimeInterval(1010))
    }

    func testAppAdoptsNewerWidgetFetchAcrossTwoStoreInstances() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("relay-connection.json")
        let app = RelaySharedState(connectionStore: .init(fileURL: url))
        let widget = RelaySharedState(connectionStore: .init(fileURL: url))
        let memory = state(mac, version: 1.125, saved: 100)
        let fetched = state(mac, version: 1.250, saved: 80)
        _ = try app.write([memory], membership: .authoritative)
        _ = try widget.write([fetched], membership: .existingOnly)
        let adopted = try app.write([memory], membership: .authoritative)
        XCTAssertEqual(adopted, [fetched])
        XCTAssertEqual(try app.connectionStore.load(), adopted)
        XCTAssertEqual(try JSONFileStorage.load(QuotaCacheState.self, from: app.quotaURL)?.snapshots, fetched.snapshots)
    }

    func testCopiesPrivateConnectionFileOnlyOnceIncludingOldSingleMacFormat() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let oldURL = root.appendingPathComponent("private/relay-connection.json")
        let newURL = root.appendingPathComponent("shared/relay-connection.json")
        try JSONFileStorage.save(mac, to: oldURL)
        let store = RelayConnectionStore(fileURL: newURL, legacyURL: oldURL)
        XCTAssertEqual(try store.load(), [RelayConnectionState(connection: mac)])
        XCTAssertEqual(try Data(contentsOf: oldURL), try Data(contentsOf: newURL))
        try store.save([])
        XCTAssertEqual(try store.load(), [])
    }

    func testWidgetRefreshUsesReaderTokensAndDoesNotRefetchFreshMacs() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let shared = RelaySharedState(connectionStore: .init(fileURL: directory.appendingPathComponent("relay-connection.json")))
        let now = Date()
        let vault = WidgetTestVault()
        let names = ["changed", "unchanged", "revoked", "fresh"]
        let initial = names.map { name -> RelayConnectionState in
            let connection = RelayConnection(channelID: UUID(), deviceID: UUID(), macName: name)
            var value = state(connection, version: 1, saved: 1)
            value.serverReceivedAt = Date(timeIntervalSince1970: 1000)
            value.cacheSavedAt = now.addingTimeInterval(name == "fresh" ? -10 : -901)
            value.widgetDeviceID = UUID()
            value.etag = "old"
            vault.save(name, for: connection.channelID)
            return value
        }
        _ = try shared.write(initial, membership: .authoritative)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WidgetTestProtocol.self]
        let refresh = WidgetRelayRefresh(sharedState: shared, client: RelayClient(session: URLSession(configuration: config)), vault: vault)
        await refresh.refreshIfNeeded(at: now)
        let states = try shared.connectionStore.load()
        XCTAssertEqual(states.map(\.connection), initial.map(\.connection))
        XCTAssertEqual(states[0].etag, "new")
        XCTAssertEqual(states[0].snapshots.first?.remainingPercent, 73)
        XCTAssertEqual(states[1].snapshots, initial[1].snapshots)
        XCTAssertGreaterThan(try XCTUnwrap(states[1].cacheSavedAt), now.addingTimeInterval(-1))
        XCTAssertNotNil(states[2].lastFailedAt)
        XCTAssertNil(vault.token(for: initial[2].connection.channelID))
        XCTAssertEqual(states[3].etag, "old")
        XCTAssertNil(states[3].lastFailedAt)
        let cache = try XCTUnwrap(JSONFileStorage.load(QuotaCacheState.self, from: shared.quotaURL))
        XCTAssertEqual(cache.snapshots.first?.remainingPercent, 73)
        XCTAssertEqual(cache.metadata(for: states[2].snapshots[0].toolID)?.consecutiveFailureCount, 1)
    }

    func testWatchMergeRetainsUnfetchedMacAndRejectsLateDataIncludingEmptyResults() {
        func envelope(_ names: [String], version: Double) -> WatchUsageSnapshotEnvelope {
            let time = epoch.addingTimeInterval(version)
            let tools = names.map { name in
                WatchToolQuotaSnapshot(id: "\(name)-\(version)", displayName: "Claude", sourceID: name,
                    serverUpdatedAt: time, sourceUpdatedAt: time, receivedAt: time, limits: [])
            }
            return WatchUsageSnapshotEnvelope(generatedAt: time, tools: tools)
        }
        let phone = envelope(["a", "b"], version: 1)
        let fresh = envelope(["a"], version: 3)
        let merged = phone.merging(fresh, partial: true)
        XCTAssertEqual(merged.tools, [phone.tools[1], fresh.tools[0]])
        XCTAssertEqual(merged.merging(envelope(["a"], version: 2), partial: true).tools, merged.tools)
        let empty = WatchUsageSnapshotEnvelope(generatedAt: epoch.addingTimeInterval(5), tools: [], sourceVersions: ["a": epoch.addingTimeInterval(4)])
        let cleared = merged.merging(empty, partial: true)
        XCTAssertEqual(cleared.tools, [phone.tools[1]])
        XCTAssertEqual(cleared.merging(fresh, partial: true).tools, cleared.tools)
        XCTAssertTrue(merged.merging(envelope([], version: 6), partial: false).tools.isEmpty)
    }
}


private final class WidgetTestVault: TokenVault, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [UUID: String] = [:]
    func token(for toolID: UUID) -> String? { lock.withLock { tokens[toolID] } }
    func save(_ token: String, for toolID: UUID) { lock.withLock { tokens[toolID] = token } }
    func deleteToken(for toolID: UUID) { lock.withLock { tokens[toolID] = nil } }
    func storedToolIDs() -> Set<UUID> { lock.withLock { Set(tokens.keys) } }
}

private final class WidgetTestProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let status: Int
        switch request.value(forHTTPHeaderField: "Authorization") {
        case "Bearer changed": status = 200
        case "Bearer unchanged": status = 304
        case "Bearer revoked": status = 401
        default: status = 500
        }
        let validRequest = request.url!.path.hasSuffix("/snapshot")
            && request.value(forHTTPHeaderField: "If-None-Match") == "old" && request.timeoutInterval == 8
        let response = HTTPURLResponse(url: request.url!, statusCode: validRequest ? status : 400,
                                      httpVersion: "HTTP/1.1", headerFields: ["ETag": "new"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if status == 200 {
            client?.urlProtocol(self, didLoad: Data(#"""
            {"version":2,"serverReceivedAt":"2026-11-25T10:00:00Z","snapshot":{"generatedAt":"2026-11-25T10:00:00Z","tools":[
            {"id":"claude","name":"Claude","symbolName":"cpu","limits":[{"id":"day","name":"Daily","primary":{"remainingPercent":73}}]}]}}
            """#.utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
