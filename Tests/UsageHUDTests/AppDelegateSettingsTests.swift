import AppKit
import Carbon
import Foundation
import SwiftUI
import Testing
@testable import UsageHUD

@Test func applicationBundleUsesRegularDockPresentation() throws {
    let testFile = URL(fileURLWithPath: #filePath)
    let projectRoot = testFile
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let plistURL = projectRoot
        .appendingPathComponent("Sources/UsageHUD/Resources/Info.plist")
    let data = try Data(contentsOf: plistURL)
    let plist = try #require(
        PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    )

    #expect(plist["LSUIElement"] == nil)
    #expect(plist["CFBundleIconFile"] as? String == "AppIcon.icns")
    #expect(
        FileManager.default.fileExists(
            atPath: projectRoot
                .appendingPathComponent("Sources/UsageHUD/Resources/AppIcon.icns")
                .path
        )
    )
}

@Test func macOSAppIconIncludesTransparentLegacyDockMask() throws {
    let testFile = URL(fileURLWithPath: #filePath)
    let iconURL = testFile
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Sources/UsageHUD/Resources/AppIcon.png")
    let image = try #require(NSImage(contentsOf: iconURL))
    var proposedRect = NSRect(origin: .zero, size: image.size)
    let cgImage = try #require(
        image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil)
    )
    let dataProvider = try #require(cgImage.dataProvider)
    let pixelData = try #require(dataProvider.data)
    let bytes = CFDataGetBytePtr(pixelData)
    let alphaOffset = cgImage.alphaInfo == .first || cgImage.alphaInfo == .premultipliedFirst
        ? 0
        : 3

    #expect(cgImage.alphaInfo != .none)
    #expect(cgImage.alphaInfo != .noneSkipFirst)
    #expect(cgImage.alphaInfo != .noneSkipLast)
    #expect(bytes?[alphaOffset] == 0)
}

@MainActor
@Test func showSettingsUsesTheMainSettingsPageWhenAvailable() {
    let delegate = AppDelegate()
    var pageCount = 0
    var sceneCount = 0
    delegate.settingsPageOpener = { pageCount += 1 }
    delegate.settingsSceneOpener = { sceneCount += 1 }
    delegate.settingsNavigation.route = [.aiTools, .remoteToolPairing]

    delegate.showSettings()

    if #available(macOS 14.0, *) {
        #expect(pageCount == 1)
        #expect(sceneCount == 0)
    } else {
        #expect(pageCount == 0)
        #expect(sceneCount == 1)
    }
    #expect(delegate.settingsNavigation.route.isEmpty)
}

@MainActor
@Test(arguments: [false, true])
func menuUpdateRequestRevealsTheInlineRowInShortSettingsWindows(alreadyOpen: Bool) async throws {
    guard #available(macOS 14.0, *) else { return }
    let domain = "usaige.settings-update.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let navigation = SettingsNavigation()
    if !alreadyOpen { navigation.updateRowRequest = UUID() }
    let settings = HUDSettingsView(
        settings: HUDSettings(defaults: defaults), snapshots: [], launchAtLogin: inertLaunchAtLogin(),
        updateController: UpdateController(manifestURLs: []), relaySync: RelaySyncController(defaults: defaults),
        localToolStatus: LocalToolStatusRegistry(detectInstallations: { [] }), navigation: navigation, refreshUsage: {}
    ).defaultAppStorage(defaults)
    let host = NSHostingView(rootView: settings)
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 760, height: 480),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    window.animationBehavior = .none
    window.orderBack(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(250))

    func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }
    // SwiftUI lays out and scrolls asynchronously, and a busy test runner can take
    // well over 250 ms to do either, so wait for each state instead of a fixed time.
    // Count this loop's own wakes, not wall-clock time, so time spent waiting
    // behind other main-actor tests doesn't use up the limit.
    func eventually(_ condition: () -> Bool) async throws -> Bool {
        var wakes = 0
        while !condition() {
            if wakes >= 200 { return false }
            try await Task.sleep(for: .milliseconds(50))
            wakes += 1
        }
        return true
    }
    let laidOut = try await eventually { scrollView(in: host)?.documentView != nil }
    #expect(laidOut)
    let scroll = try #require(scrollView(in: host))
    let document = try #require(scroll.documentView)
    if alreadyOpen {
        let isTall = try await eventually { document.bounds.height > scroll.documentVisibleRect.height + 80 }
        #expect(isTall)
        #expect(scroll.documentVisibleRect.maxY < document.bounds.maxY - 80)
        navigation.updateRowRequest = UUID()
    }
    let revealed = try await eventually { scroll.documentVisibleRect.maxY >= document.bounds.maxY - 2 }
    #expect(revealed)
}

@MainActor
@Test func reopeningFromDockRequestsTheMainWindow() {
    let delegate = AppDelegate()
    let appDelegate: NSApplicationDelegate = delegate
    var openCount = 0
    var settingsOpenCount = 0
    delegate.mainWindowOpener = { openCount += 1 }
    delegate.settingsSceneOpener = { settingsOpenCount += 1 }

    let handled = appDelegate.applicationShouldHandleReopen?(
        NSApplication.shared,
        hasVisibleWindows: false
    )

    #expect(handled == true)
    #expect(openCount == 1)
    #expect(settingsOpenCount == 0)
}

@MainActor
@Test func normalLaunchOpensMainWindowAndBackgroundLaunchDoesNot() {
    #expect(AppDelegate.shouldShowMainWindow(arguments: [], launchEvent: nil))
    #expect(!AppDelegate.shouldShowMainWindow(arguments: ["--background"], launchEvent: nil))
    let event = NSAppleEventDescriptor(
        eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
        targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
        transactionID: AETransactionID(kAnyTransactionID)
    )
    event.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)), forKeyword: AEKeyword(keyAEPropData))
    #expect(!AppDelegate.shouldShowMainWindow(arguments: [], launchEvent: event))
    #expect(AppDelegate.shouldShowMainWindow(arguments: ["--show-main"], launchEvent: event))
    event.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsServiceItem)), forKeyword: AEKeyword(keyAEPropData))
    #expect(!AppDelegate.shouldShowMainWindow(arguments: [], launchEvent: event))
}

@MainActor
@Test func mainWindowCommandsFocusSectionsWithoutLeavingOverview() {
    guard #available(macOS 14.0, *) else { return }
    let presentation = BranchesPaperweightPresentation()
    #expect(presentation.destination == .overview)
    presentation.show(.memory)
    presentation.navigate(to: .cleanup)
    #expect(presentation.destination == .overview)
    #expect(presentation.focusRequest?.section == .clean)
    #expect(presentation.selectedSection == .clean)
    #expect(presentation.modernPage == .clean)
    presentation.show(.memory)
    #expect(presentation.destination == .overview)
    #expect(presentation.request?.front == .memory)
    #expect(presentation.selectedSection == .resources)
    presentation.navigate(to: .worktrees)
    #expect(presentation.destination == .overview)
    #expect(presentation.focusRequest?.section == .branches)
    let firstBranchFocus = presentation.focusRequest?.id
    presentation.navigate(to: .worktrees)
    #expect(presentation.focusRequest?.id != firstBranchFocus)
    #expect(presentation.request?.front == .memory)
    presentation.navigate(to: .resources)
    #expect(presentation.destination == .overview)
    #expect(presentation.focusRequest?.section == .resources)
    #expect(presentation.request?.front == .memory)
    presentation.navigate(to: .settings)
    #expect(presentation.destination == .overview)
    #expect(presentation.focusRequest?.section == .settings)
    #expect(presentation.selectedSection == .settings)
    presentation.focus(.overview)
    #expect(presentation.selectedSection == .overview)
    #expect(presentation.focusRequest?.section == .overview)
    let firstOverviewFocus = presentation.focusRequest?.id
    presentation.focus(.overview)
    #expect(presentation.focusRequest?.id != firstOverviewFocus)
}

@MainActor
@Test func openingSettingsNeverBringsBackTheWhatsNewWindow() {
    let whatsNew = WhatsNewWindowController(updateController: UpdateController()).window!
    let settings = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 520, height: 580),
        styleMask: [.titled, .closable],
        backing: .buffered,
        defer: false
    )
    settings.title = "usAIge Settings"
    let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 84, height: 120),
        styleMask: [.titled, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )

    #expect(!SettingsScenePresenter.isSettingsWindow(whatsNew))
    #expect(!SettingsScenePresenter.isSettingsWindow(panel))
    #expect(SettingsScenePresenter.isSettingsWindow(settings))
    // What's New listed first, as it is once it has been shown, must lose.
    #expect(SettingsScenePresenter.settingsWindow(in: [whatsNew, panel, settings]) === settings)
    #expect(SettingsScenePresenter.settingsWindow(in: [whatsNew, panel]) == nil)

    let untitledSettings = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 520, height: 580),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
    )
    #expect(SettingsScenePresenter.settingsWindow(in: [whatsNew, untitledSettings]) === untitledSettings)
}

@MainActor
@Test func openingSettingsNeverBringsBackTheBranchesWindow() {
    let branches = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
        styleMask: [.titled, .closable],
        backing: .buffered,
        defer: false
    )
    branches.identifier = AppWindowIdentifiers.branches
    #expect(!SettingsScenePresenter.isSettingsWindow(branches))
    #expect(SettingsScenePresenter.settingsWindow(in: [branches]) == nil)
}

@MainActor
@Test func branchesWindowControllerUsesTheIdentifierSettingsLooksFor() async throws {
    guard #available(macOS 14.0, *) else { return }
    // Git runs off the main thread, which timing-sensitive tests need free.
    let fixture = try await Task.detached { try GitFixture() }.value
    let store = BranchesStore(scanner: fixture.scanner())
    let controller = BranchesWindowController(store: store, onClose: {})
    #expect(controller.window?.identifier == AppWindowIdentifiers.branches)
    #expect(controller.window?.isReleasedWhenClosed == false)
    #expect(controller.window?.contentView != nil)
}

/// An unused feature must cost nothing: once the window closes, its store and
/// everything the scan read have to go, even mid-scan.
@MainActor
@Test func closingTheBranchesWindowLetsItsStateGo() async throws {
    guard #available(macOS 14.0, *) else { return }
    // Git runs off the main thread, which timing-sensitive tests need free.
    let fixture = try await Task.detached {
        let fixture = try GitFixture()
        try fixture.squashMerged("topic", pullRequest: nil)
        return fixture
    }.value
    weak var releasedStore: BranchesStore?
    weak var releasedController: BranchesWindowController?
    var closeCount = 0
    do {
        let defaults = try #require(UserDefaults(suiteName: "usaige.branches.test.\(UUID().uuidString)"))
        let store = BranchesStore(defaults: defaults, scanner: fixture.scanner())
        var controller: BranchesWindowController? = BranchesWindowController(store: store) { closeCount += 1 }
        releasedStore = store
        releasedController = controller
        store.windowOpened()
        controller?.window?.close()
        controller = nil
    }
    #expect(closeCount == 1)
    let deadline = Date().addingTimeInterval(30)
    while releasedStore != nil || releasedController != nil, Date() < deadline {
        try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(releasedStore == nil)
    #expect(releasedController == nil)
}


/// Closing the window must not abandon an already authorized cleanup or lose
/// its result. Reopening restores the same store and navigation request.
@MainActor
@Test func closingDuringCleanupKeepsItsResultForReopening() async throws {
    guard #available(macOS 14.0, *) else { return }
    let fixture = try await Task.detached {
        let fixture = try GitFixture()
        try fixture.squashMerged("topic", pullRequest: nil)
        return fixture
    }.value
    let scanner = fixture.scanner()
    let snapshot = await fixture.scan(with: scanner)
    let row = try #require(snapshot.row(branch: "topic"))
    let store = BranchesStore(scanner: scanner, initialSnapshot: snapshot)
    var closeCount = 0
    let controller = BranchesWindowController(store: store) { closeCount += 1 }
    controller.presentation.navigate(to: .cleanup)
    store.startDelete([row])
    #expect(store.isDeleting)
    controller.window?.close()
    #expect(closeCount == 0)
    #expect(controller.window?.contentView == nil)
    let deadline = Date().addingTimeInterval(30)
    while store.isDeleting, Date() < deadline {
        try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(!store.isDeleting)
    let result = try #require(store.resultMessage)
    #expect(result.deletedCount == 1)
    controller.present()
    #expect(controller.window?.contentView != nil)
    #expect(controller.presentation.destination == .overview)
    #expect(controller.presentation.focusRequest?.section == .clean)
    #expect(controller.presentation.modernPage == .clean)
    #expect(store.resultMessage?.id == result.id)
    controller.window?.close()
    #expect(closeCount == 0)
    controller.present()
    #expect(store.resultMessage?.id == result.id)
    store.resultMessage = nil
    controller.window?.close()
    #expect(closeCount == 1)
}

@MainActor
@Test func theNativeMenuOpensTheSelectedDestinationOnClick() throws {
    _ = NSApplication.shared
    var actions: [String] = []
    var installs = 0
    var removals = 0
    var attachedMenu: NSMenu?
    let delegate = AppDelegate()
    delegate.settingsPageOpener = { actions.append("settings") }
    delegate.settingsSceneOpener = { actions.append("settings") }
    let button = NSButton()
    let icon = MenuBarIconController(
        openWindow: { actions.append("window") },
        showPanel: { actions.append("panel") },
        refresh: { actions.append("refresh") },
        openSettings: delegate.showSettings,
        checkForUpdates: {
            #expect(delegate.settingsNavigation.route.isEmpty)
            actions.append("updates")
        }
    ) {
        installs += 1
        return MenuBarIconController.Item(button: button, setMenu: { attachedMenu = $0 }, remove: { removals += 1 })
    }
    icon.setVisible(true)
    defer { icon.setVisible(false) }
    icon.setVisible(true)
    #expect(installs == 1)
    #expect(!button.trackingAreas.contains { $0.owner === icon })
    #expect(button.toolTip == AppLanguage.text("Click for the usAIge menu."))
    let event = try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero,
        modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
        trackingNumber: 0, userData: nil))
    icon.mouseEntered(with: event)
    #expect(actions.isEmpty)
    let menu = try #require(attachedMenu)
    #expect(menu.items.filter { !$0.isSeparatorItem }.map(\.title) == [
        "Open usAIge", "Show Floating Panel", "Refresh", "Settings…", "Check for Updates", "Quit usAIge"
    ])
    let refresh = try #require(menu.item(withTitle: "Refresh"))
    #expect(refresh.keyEquivalent == "r")
    #expect(refresh.keyEquivalentModifierMask == .command)
    #expect(menu.item(withTitle: "Settings…")?.keyEquivalent == ",")
    let quit = try #require(menu.item(withTitle: "Quit usAIge"))
    #expect(quit.action == #selector(NSApplication.terminate(_:)))
    #expect(quit.target === NSApplication.shared)
    #expect(quit.keyEquivalent == "q")
    let updates = try #require(menu.item(withTitle: "Check for Updates"))
    #expect(updates.keyEquivalent.isEmpty)
    for title in ["Open usAIge", "Show Floating Panel", "Refresh", "Settings…"] {
        menu.performActionForItem(at: menu.indexOfItem(withTitle: title))
    }
    #expect(actions == ["window", "panel", "refresh", "settings"])

    delegate.settingsNavigation.route = [.feedback]
    actions.removeAll()
    menu.performActionForItem(at: menu.index(of: updates))
    #expect(actions == ["settings", "updates"])
    menu.performActionForItem(at: menu.index(of: updates))
    #expect(actions == ["settings", "updates", "settings", "updates"])
    icon.setVisible(false)
    icon.setVisible(false)
    #expect(removals == 1)
    #expect(attachedMenu == nil)
}
