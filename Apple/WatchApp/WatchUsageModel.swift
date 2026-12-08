import Combine
import Foundation
import WatchConnectivity
import WidgetKit

@MainActor
final class WatchUsageModel: NSObject, ObservableObject {
    @Published private(set) var envelope: WatchUsageSnapshotEnvelope?
    @Published private(set) var isRefreshing = false
    @Published private(set) var phoneIsReachable = false
    @Published private(set) var hasCellularCredentials = false
    @Published var errorMessage: String?

    private let cache: WatchSnapshotFileStore
    private let credentialStore: WatchRelayCredentialStore
    private let installationID: UUID
    private let session: WCSession?
    private var isProvisioning = false

    override init() {
        cache = WatchSnapshotFileStore(fileURL: AppGroup.snapshotURL())
        credentialStore = WatchRelayCredentialStore()
        installationID = WatchInstallationIdentity.current()
        #if DEBUG
        if UsageDemoData.isEnabled {
            session = nil
            let demo = UsageDemoData.envelope()
            envelope = demo
            super.init()
            // Hand the sample readings to the complication too, so it can be
            // checked on a Simulator watch face without a paired Mac.
            try? cache.save(demo)
            WidgetCenter.shared.reloadTimelines(ofKind: AppGroup.widgetKind)
            return
        }
        #endif
        session = WCSession.isSupported() ? .default : nil
        envelope = try? cache.load()
        hasCellularCredentials = !((try? credentialStore.load()) ?? []).isEmpty
        super.init()
        session?.delegate = self
        session?.activate()
        phoneIsReachable = session?.isReachable ?? false
        if envelope != nil {
            WidgetCenter.shared.reloadTimelines(ofKind: AppGroup.widgetKind)
        }
        if !AppGroup.sharedContainerIsAvailable() {
            errorMessage = "The complication cache is unavailable. Reinstall a signed usAIge build."
        }
    }

    var isStale: Bool {
        guard let envelope, !envelope.tools.isEmpty else { return true }
        let now = Date()
        return envelope.tools.contains { $0.isStale(at: now) }
    }

    func refresh() {
        #if DEBUG
        guard !UsageDemoData.isEnabled else { return }
        #endif
        guard !isRefreshing else { return }
        if let session, session.activationState == .activated, session.isReachable {
            refreshFromPhone(session)
        } else {
            refreshFromServer()
        }
    }

    var canRefresh: Bool { phoneIsReachable || hasCellularCredentials }

    func refreshIfNeeded() {
        #if DEBUG
        guard !UsageDemoData.isEnabled else { return }
        #endif
        guard isStale, canRefresh else { return }
        refresh()
    }

    private func refreshFromPhone(_ session: WCSession) {
        isRefreshing = true
        sendRefreshMessage(session)
    }

    // WatchConnectivity invokes reply and error handlers on its own operation queue.
    // Create the closures outside MainActor isolation so Swift 6 does not enforce the
    // main executor before the handlers can explicitly hop back to it.
    private nonisolated func sendRefreshMessage(_ session: WCSession) {
        session.sendMessage(
            [WatchMessageKey.command: WatchMessageKey.refresh],
            replyHandler: { [weak self] reply in
                guard let data = reply[WatchMessageKey.snapshot] as? Data else {
                    Task { @MainActor in
                        self?.isRefreshing = false
                        self?.errorMessage = "The iPhone did not return current limits."
                    }
                    return
                }
                self?.decodeAndAccept(data)
            },
            errorHandler: { [weak self] error in
                Task { @MainActor in
                    self?.isRefreshing = false
                    self?.errorMessage = error.localizedDescription
                    // Keep the WatchConnectivity failure visible when the
                    // server path cannot even start; it is the more useful
                    // reason for the person looking at the Watch.
                    self?.refreshFromServer(preservingErrorMessage: true)
                }
            }
        )
    }

    private func refreshFromServer(preservingErrorMessage: Bool = false) {
        let credentials = (try? credentialStore.load()) ?? []
        guard !credentials.isEmpty else {
            if !preservingErrorMessage || errorMessage == nil {
                errorMessage = "Open usAIge on this Watch once with your paired iPhone nearby to enable direct sync."
            }
            return
        }
        isRefreshing = true
        Task { [weak self] in
            guard let self else { return }
            defer { isRefreshing = false }
            do {
                let (result, saved) = try await WatchRelaySync.refresh(
                    credentials, cache: cache, store: credentialStore
                )
                hasCellularCredentials = !(try credentialStore.load()).isEmpty
                guard let saved else {
                    errorMessage = result.errorMessage ?? "The usAIge server could not be reached."
                    return
                }
                envelope = saved
                WidgetCenter.shared.reloadTimelines(ofKind: AppGroup.widgetKind)
                errorMessage = result.failedCount > 0 ? "Some Macs could not be refreshed from the usAIge server." : nil
            } catch {
                errorMessage = "Could not save the latest limits."
            }
        }
    }

    /// Asks the iPhone for relay credentials only while a paired Mac has
    /// none yet; every provision rotates the Watch's read token on the
    /// relay, so repeating it on each snapshot would be a write per update.
    private func provisionCellularIfPossible() {
        guard !isProvisioning,
              let session,
              session.activationState == .activated,
              session.isReachable,
              needsCellularProvisioning else { return }
        isProvisioning = true
        sendProvisionMessage(session, installationID: installationID)
    }

    private var needsCellularProvisioning: Bool {
        let stored = Set(((try? credentialStore.load()) ?? []).map(\.channelID))
        guard !stored.isEmpty else { return true }
        let paired = Set((envelope?.tools ?? []).compactMap { tool in
            tool.sourceID.flatMap(UUID.init(uuidString:))
        })
        return !paired.isSubset(of: stored)
    }

    private nonisolated func sendProvisionMessage(
        _ session: WCSession,
        installationID: UUID
    ) {
        session.sendMessage(
            [
                WatchMessageKey.command: WatchMessageKey.provisionCellular,
                WatchMessageKey.installationID: installationID.uuidString.lowercased(),
            ],
            replyHandler: { [weak self] reply in
                guard let data = reply[WatchMessageKey.relayCredentials] as? Data,
                      let credentials = try? WatchRelayCredentialCodec.decode(data) else {
                    Task { @MainActor in self?.isProvisioning = false }
                    return
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    do {
                        try credentialStore.save(credentials)
                        hasCellularCredentials = !credentials.isEmpty
                    } catch {
                        errorMessage = "Cellular sync credentials could not be saved."
                    }
                    isProvisioning = false
                }
            },
            errorHandler: { [weak self] _ in
                Task { @MainActor in self?.isProvisioning = false }
            }
        )
    }

    private nonisolated func decodeAndAccept(_ data: Data) {
        do {
            let envelope = try WatchUsageSnapshotCodec.decode(data)
            Task { @MainActor [weak self] in
                self?.accept(envelope)
            }
        } catch {
            Task { @MainActor [weak self] in
                self?.isRefreshing = false
                self?.errorMessage = "The iPhone sent an unsupported usage snapshot."
            }
        }
    }

    private func accept(_ newEnvelope: WatchUsageSnapshotEnvelope) {
        guard newEnvelope.schemaVersion == WatchUsageSnapshotEnvelope.currentSchemaVersion else {
            isRefreshing = false
            errorMessage = "Update usAIge on both devices to continue."
            return
        }

        do {
            envelope = try cache.save(newEnvelope)
            isRefreshing = false
            errorMessage = AppGroup.sharedContainerIsAvailable()
                ? nil
                : "The complication cache is unavailable. Reinstall a signed usAIge build."
            WidgetCenter.shared.reloadTimelines(ofKind: AppGroup.widgetKind)
        } catch {
            isRefreshing = false
            errorMessage = "Could not save the latest limits."
        }
    }
}

extension WatchUsageModel: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let isReachable = session.isReachable
        let errorDescription = error?.localizedDescription
        Task { @MainActor [weak self] in
            self?.phoneIsReachable = isReachable
            if let errorDescription { self?.errorMessage = errorDescription }
            if isReachable { self?.provisionCellularIfPossible() }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let isReachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.phoneIsReachable = isReachable
            if isReachable { self?.provisionCellularIfPossible() }
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        guard let data = applicationContext[WatchMessageKey.snapshot] as? Data else { return }
        decodeAndAccept(data)
        Task { @MainActor [weak self] in
            self?.provisionCellularIfPossible()
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveUserInfo userInfo: [String: Any] = [:]
    ) {
        guard let data = userInfo[WatchMessageKey.snapshot] as? Data else { return }
        decodeAndAccept(data)
    }
}

private enum WatchInstallationIdentity {
    private static let key = "usAIge.watch.installationID"

    static func current(defaults: UserDefaults = .standard) -> UUID {
        if let value = defaults.string(forKey: key), let identifier = UUID(uuidString: value) {
            return identifier
        }
        let identifier = UUID()
        defaults.set(identifier.uuidString.lowercased(), forKey: key)
        return identifier
    }
}
