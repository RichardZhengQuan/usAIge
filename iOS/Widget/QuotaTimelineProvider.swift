import Foundation
import WidgetKit

enum QuotaWidgetState: Sendable {
    case current([QuotaSnapshot])
    case stale([QuotaSnapshot], oldestUpdate: Date)
    case empty
    case error

    var snapshots: [QuotaSnapshot] {
        switch self {
        case let .current(snapshots), let .stale(snapshots, _):
            snapshots
        case .empty, .error:
            []
        }
    }
}

struct QuotaTimelineEntry: TimelineEntry, Sendable {
    let date: Date
    let state: QuotaWidgetState
}

struct QuotaTimelineProvider: AppIntentTimelineProvider {
    typealias Entry = QuotaTimelineEntry
    typealias Intent = UsageWidgetConfigurationIntentV2

    /// WidgetKit treats this as a request, not a guaranteed refresh deadline.
    static let requestedRefreshInterval: TimeInterval = 15 * 60

    private let cache = SharedQuotaCache()

    func placeholder(in context: Context) -> QuotaTimelineEntry {
        QuotaTimelineEntry(date: .now, state: .empty)
    }

    func snapshot(
        for configuration: UsageWidgetConfigurationIntentV2,
        in context: Context
    ) async -> QuotaTimelineEntry {
        entry(
            at: .now,
            cachedState: try? await cache.load(),
            configuration: configuration,
            family: context.family
        )
    }

    func timeline(
        for configuration: UsageWidgetConfigurationIntentV2,
        in context: Context
    ) async -> Timeline<QuotaTimelineEntry> {
        if #available(iOS 26, *) {
            async let registration: Void = WidgetPushRegistration.registerAll()
            await WidgetRelayRefresh().refreshIfNeeded()
            await registration
        } else {
            await WidgetRelayRefresh().refreshIfNeeded()
        }
        let now = Date()
        // One cache read feeds both entries so they cannot describe two
        // different generations of the cache.
        let cachedState = try? await cache.load()
        let currentEntry = entry(
            at: now,
            cachedState: cachedState,
            configuration: configuration,
            family: context.family
        )
        var entries = [currentEntry]

        // If a system refresh is delayed, this prebuilt entry keeps the
        // widget honest about cached data becoming stale.
        if case let .current(snapshots) = currentEntry.state,
           let cachedState,
           let staleDate = earliestStaleDate(in: snapshots, cacheState: cachedState),
           staleDate > now {
            entries.append(
                QuotaTimelineEntry(
                    date: staleDate,
                    state: .stale(
                        snapshots,
                        oldestUpdate: oldestUpdate(in: snapshots) ?? now
                    )
                )
            )
        }

        return Timeline(
            entries: entries,
            policy: .after(now.addingTimeInterval(Self.requestedRefreshInterval))
        )
    }

    private func entry(
        at date: Date,
        cachedState: QuotaCacheState?,
        configuration: UsageWidgetConfigurationIntentV2,
        family: WidgetFamily
    ) -> QuotaTimelineEntry {
        guard let cachedState else { return QuotaTimelineEntry(date: date, state: .error) }
        let snapshots = selectedSnapshots(
            from: cachedState.snapshots,
            configuration: configuration,
            family: family
        )
        guard !snapshots.isEmpty else {
            return QuotaTimelineEntry(date: date, state: .empty)
        }

        if snapshots.contains(where: { isStale($0, in: cachedState, at: date) }) {
            return QuotaTimelineEntry(
                date: date,
                state: .stale(
                    snapshots,
                    oldestUpdate: oldestUpdate(in: snapshots) ?? cachedState.savedAt
                )
            )
        }

        return QuotaTimelineEntry(date: date, state: .current(snapshots))
    }

    private func earliestStaleDate(
        in snapshots: [QuotaSnapshot],
        cacheState: QuotaCacheState
    ) -> Date? {
        snapshots.map { snapshot in
            let metadata = cacheState.metadata(for: snapshot.toolID)
            if let metadata, metadata.consecutiveFailureCount > 0 {
                return snapshot.updatedAt
            }
            return metadata?.nextRefreshAt
                ?? snapshot.updatedAt.addingTimeInterval(Self.requestedRefreshInterval)
        }.min()
    }

    private func isStale(
        _ snapshot: QuotaSnapshot,
        in cacheState: QuotaCacheState,
        at date: Date
    ) -> Bool {
        if let metadata = cacheState.metadata(for: snapshot.toolID),
           metadata.consecutiveFailureCount > 0 {
            return true
        }
        if let nextRefreshAt = cacheState.metadata(for: snapshot.toolID)?.nextRefreshAt {
            return date >= nextRefreshAt
        }
        return snapshot.isStale(at: date, maximumAge: Self.requestedRefreshInterval)
    }

    private func oldestUpdate(in snapshots: [QuotaSnapshot]) -> Date? {
        snapshots.map(\QuotaSnapshot.updatedAt).min()
    }

    private func selectedSnapshots(
        from snapshots: [QuotaSnapshot],
        configuration: UsageWidgetConfigurationIntentV2,
        family: WidgetFamily
    ) -> [QuotaSnapshot] {
        let maximumCount = family == .systemSmall ? 1 : 4
        return WidgetLimitSelection.resolve(
            selectedIDs: configuration.selectedLimitIDs,
            from: snapshots,
            maximumCount: maximumCount
        )
    }

    static func areInDisplayOrder(_ left: QuotaSnapshot, _ right: QuotaSnapshot) -> Bool {
        WidgetLimitSelection.areInDisplayOrder(left, right)
    }
}
