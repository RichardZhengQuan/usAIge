import AppKit
import Testing
@testable import UsageHUD

private let visible = CGRect(x: 0, y: 25, width: 1_440, height: 875)
private let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
private let size = CGSize(width: 260, height: 220)

@Test func fullHeightRailCoversTheLastWindowPointAtFractionalScales() {
    let display = CGRect(x: -1440, y: 80, width: 1440, height: 900)
    for edge in [MagnetEdge.left, .right] {
        let frame = MagnetGeometry.edgeRailFrame(width: 166.0664, edge: edge, screenFrame: display, visibleFrame: display)
        #expect(frame.width == 167)
        #expect(frame.minY == display.minY && frame.maxY == display.maxY)
        #expect(edge == .left ? frame.minX == display.minX : frame.maxX == display.maxX)
    }
}

@Test func magnetSnapsOnlyDropsNearAnEdge() {
    #expect(MagnetGeometry.edge(toSnap: CGRect(x: 10, y: 100, width: 260, height: 220), in: visible) == .left)
    #expect(MagnetGeometry.edge(toSnap: CGRect(x: 1_160, y: 100, width: 260, height: 220), in: visible) == .right)
    #expect(MagnetGeometry.edge(toSnap: CGRect(x: 600, y: 100, width: 260, height: 220), in: visible) == nil)
    #expect(MagnetGeometry.edge(toSnap: CGRect(x: 33, y: 100, width: 260, height: 220), in: visible) == nil)
    // Dragged past the edge still counts as that edge.
    #expect(MagnetGeometry.edge(toSnap: CGRect(x: -40, y: 100, width: 260, height: 220), in: visible) == .left)
}

@Test func magnetDockedFrameIsFlushAndInsideTheVisibleFrame() {
    let left = MagnetGeometry.dockedFrame(size: size, edge: .left, y: 300, visibleFrame: visible)
    #expect(left == CGRect(x: 0, y: 300, width: 260, height: 220))

    let right = MagnetGeometry.dockedFrame(size: size, edge: .right, y: 5_000, visibleFrame: visible)
    #expect(right.maxX == visible.maxX)
    #expect(right.maxY == visible.maxY)

    let low = MagnetGeometry.dockedFrame(size: size, edge: .right, y: -50, visibleFrame: visible)
    #expect(low.minY == visible.minY)
}

@Test func magnetHiddenFrameLeavesAPeekPastThePhysicalEdge() {
    let docked = MagnetGeometry.dockedFrame(size: size, edge: .left, y: 300, visibleFrame: visible)
    let hidden = MagnetGeometry.hiddenFrame(from: docked, edge: .left, screenFrame: screen)
    #expect(hidden.maxX == screen.minX + MagnetGeometry.hiddenPeek)
    #expect(hidden.minY == docked.minY)

    let dockedRight = MagnetGeometry.dockedFrame(size: size, edge: .right, y: 300, visibleFrame: visible)
    let hiddenRight = MagnetGeometry.hiddenFrame(from: dockedRight, edge: .right, screenFrame: screen)
    #expect(hiddenRight.minX == screen.maxX - MagnetGeometry.hiddenPeek)
}

@Test(arguments: [CGFloat(1), CGFloat(2)])
func magnetRevealsOnlyOnTheOutermostPixelOfTheDockedEdge(scale: CGFloat) {
    let display = screen.offsetBy(dx: -1_440, dy: 30)
    let pixel = 1 / scale
    func reveals(_ edge: MagnetEdge, at x: CGFloat, y: CGFloat = 450) -> Bool {
        MagnetGeometry.pointerReveals(
            pointer: CGPoint(x: x, y: y), edge: edge, screenFrame: display, backingScaleFactor: scale
        )
    }

    #expect(reveals(.left, at: display.minX))
    #expect(reveals(.right, at: display.maxX - pixel))
    #expect(!reveals(.right, at: display.minX))
    #expect(!reveals(.left, at: display.minX + pixel))
    #expect(!reveals(.right, at: display.maxX - 1.5 * pixel))
    #expect(!reveals(.left, at: display.minX - pixel))
    #expect(!reveals(.right, at: display.maxX))
    #expect(!reveals(.left, at: display.minX, y: display.minY))
    #expect(reveals(.left, at: display.minX, y: display.maxY))
    #expect(!reveals(.left, at: display.minX, y: display.maxY + 1))
}

@Test func magnetHidesOnlyOnceThePointerIsClearOfTheRail() {
    let frame = CGRect(x: 0, y: 300, width: 260, height: 220)
    #expect(!MagnetGeometry.pointerIsClear(of: frame, pointer: CGPoint(x: 100, y: 400)))
    #expect(!MagnetGeometry.pointerIsClear(of: frame, pointer: CGPoint(x: 261, y: 400)))
    #expect(MagnetGeometry.pointerIsClear(of: frame, pointer: CGPoint(x: 264, y: 400)))
    #expect(MagnetGeometry.pointerIsClear(of: frame, pointer: CGPoint(x: 400, y: 400)))
}

@MainActor
@Test func magnetSettingsPersistTheDockedEdge() {
    let defaults = isolatedDefaults()
    var settings: HUDSettings? = HUDSettings(defaults: defaults)
    settings?.setPosition(CGPoint(x: 0, y: 300), edge: .left, for: "display-1")
    settings?.setPosition(CGPoint(x: 40, y: 60), for: "display-2")
    settings = nil

    let restored = HUDSettings(defaults: defaults)
    #expect(restored.magnetEdge(for: "display-1") == .left)
    #expect(restored.position(for: "display-1") == CGPoint(x: 0, y: 300))
    #expect(restored.magnetEdge(for: "display-2") == nil)
}

@MainActor
@Test func magnetControllerDocksHidesAndRevealsAroundThePointer() async throws {
    guard let mainScreen = NSScreen.main else { return }
    let pointer = TestPointer(location: CGPoint(x: 700, y: 400))
    let controller = MagnetController(pointerLocation: { pointer.location })
    let panel = NSPanel(
        contentRect: CGRect(origin: .zero, size: size),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    controller.attach(to: panel)
    var recorded: [(MagnetEdge?, CGRect)] = []
    controller.onDockingChanged = { edge, frame, _ in recorded.append((edge, frame)) }

    controller.dock(to: .right, y: 300, on: mainScreen, animated: false)
    let dockedFrame = panel.frame
    #expect(controller.isDocked)
    #expect(controller.isRevealed)
    #expect(panel.frame.maxX == mainScreen.visibleFrame.maxX)
    #expect(recorded.last?.0 == .right)

    // The pointer is away from the rail, so the scheduled hide fires. The
    // hide task shares the main actor with every other test, so wait for the
    // state instead of racing its timer. Other tests can hold the main actor
    // for tens of seconds on a busy CI runner, so count this loop's own wakes
    // rather than wall-clock time: time spent waiting behind other tests does
    // not use up the limit. The loop stops as soon as the rail hides.
    var wakes = 0
    while controller.isRevealed, wakes < 600 {
        try await Task.sleep(nanoseconds: 50_000_000)
        wakes += 1
    }
    #expect(!controller.isRevealed)

    // Pushing the pointer against the docked edge brings it back.
    let dockedEdge = CGPoint(x: mainScreen.frame.maxX.nextDown, y: mainScreen.frame.midY)
    pointer.location = dockedEdge
    controller.handlePointer(at: dockedEdge)
    #expect(controller.isRevealed)
    #expect(!panel.ignoresMouseEvents)

    // Once the hide starts, returning over its old footprint can't reopen it.
    pointer.location = CGPoint(x: -10_000, y: -10_000)
    controller.hide()
    #expect(!controller.isRevealed)
    #expect(panel.ignoresMouseEvents)
    pointer.location = CGPoint(x: dockedFrame.midX, y: dockedFrame.midY)
    controller.handlePointer(at: pointer.location)
    #expect(!controller.isRevealed)
    #expect(panel.ignoresMouseEvents)

    pointer.location = dockedEdge
    controller.handlePointer(at: dockedEdge)
    #expect(controller.isRevealed)
    #expect(!panel.ignoresMouseEvents)

    // Crossing back during the short exit grace keeps the rail in place.
    #expect(MagnetController.hideDelay <= 0.15)
    pointer.location = CGPoint(x: mainScreen.visibleFrame.maxX - size.width - 5, y: 330)
    controller.handlePointer(at: pointer.location)
    pointer.location = CGPoint(x: mainScreen.visibleFrame.maxX - 20, y: 330)
    controller.handlePointer(at: pointer.location)
    try await Task.sleep(nanoseconds: UInt64((MagnetController.hideDelay + 0.1) * 1_000_000_000))
    #expect(controller.isRevealed)
    controller.undock()
    #expect(!controller.isDocked)
    #expect(recorded.last?.0 == nil)
}

@MainActor
@Test func magnetRemembersTheDockedDisplayWhileHidden() throws {
    guard let mainScreen = NSScreen.main else { return }
    let controller = MagnetController(pointerLocation: { CGPoint(x: -10_000, y: -10_000) })
    let panel = NSPanel(
        contentRect: CGRect(origin: .zero, size: size),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    controller.attach(to: panel)
    controller.dock(to: .right, y: 300, on: mainScreen, animated: false)
    #expect(MagnetController.displayID(of: mainScreen) != nil)
    #expect(controller.dockedScreen == mainScreen)

    // Slide it off screen and confirm the docked display is still the one
    // the reveal edge is measured against, not whatever the panel overlaps.
    controller.hide()
    #expect(!controller.isRevealed)
    #expect(controller.dockedScreen == mainScreen)
    controller.handlePointer(at: CGPoint(x: mainScreen.frame.maxX.nextDown, y: mainScreen.frame.midY))
    #expect(controller.isRevealed)
    controller.undock()
    #expect(controller.dockedScreen == (panel.screen ?? NSScreen.main))
}

@MainActor
private final class TestPointer {
    var location: CGPoint
    init(location: CGPoint) { self.location = location }
}

private func isolatedDefaults() -> UserDefaults {
    let suite = "usaige-magnet-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

@MainActor
@Test func magnetKeepsTheDockedHeightWhenLayoutClampsItForAWhile() throws {
    guard let mainScreen = NSScreen.main else { return }
    let controller = MagnetController(pointerLocation: { CGPoint(x: -10_000, y: -10_000) })
    let panel = NSPanel(
        contentRect: CGRect(origin: .zero, size: size),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    controller.attach(to: panel)
    let visible = mainScreen.visibleFrame
    let topY = visible.maxY - size.height
    controller.dock(to: .right, y: topY, on: mainScreen, animated: false)
    #expect(panel.frame.minY == topY)

    // A taller rail (or a shorter stand-in display) has to sit lower, but
    // once it fits again it returns to where the user docked it.
    controller.panelDidResize(to: CGSize(width: size.width, height: size.height + 120))
    #expect(panel.frame.minY < topY)
    controller.panelDidResize(to: size)
    #expect(panel.frame.minY == topY)
    controller.undock()
}

/// Changing the rail's look in Settings slides a hidden rail out so the
/// change shows, and it stays out until the moment passes.
@MainActor
@Test func aHiddenRailSlidesOutBrieflyToShowAChange() throws {
    guard let mainScreen = NSScreen.main else { return }
    let controller = MagnetController(pointerLocation: { CGPoint(x: -10_000, y: -10_000) })
    let panel = NSPanel(
        contentRect: CGRect(origin: .zero, size: size),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    controller.attach(to: panel)
    controller.dock(to: .right, y: 300, on: mainScreen, animated: false)
    controller.hide()
    #expect(!controller.isRevealed)

    controller.showBriefly(for: 60)
    #expect(controller.isRevealed)
    // The pointer is far away, but the change is still being shown.
    controller.hide()
    #expect(controller.isRevealed)

    controller.showBriefly(for: -1)
    controller.hide()
    #expect(!controller.isRevealed)
    controller.undock()
}
