import AppKit

/// Magnet: drop the rail near the left or right edge of a display and it
/// docks flush there. A docked rail slides off screen when the pointer leaves
/// it and slides back when the pointer pushes against that edge, like the
/// Dock. Docking is per display and survives relaunch.
@MainActor
final class MagnetController {
    static let hideDelay: TimeInterval = 0.12
    static let animationDuration: TimeInterval = 0.15
    private static let pollInterval: TimeInterval = 0.08

    /// Called when the rail docks, undocks, or is dragged while docked, with
    /// the edge (nil when undocked), the docked frame, and the display.
    var onDockingChanged: ((MagnetEdge?, CGRect, NSScreen) -> Void)?
    /// True while something beside the rail needs it to stay out, such as a
    /// card the pointer is on, which would otherwise slide away with it.
    var keepsRevealed: () -> Bool = { false }
    var onWillHide: (() -> Void)?

    private(set) var edge: MagnetEdge?
    private(set) var isRevealed = true {
        didSet { panel?.ignoresMouseEvents = !isRevealed }
    }
    /// A full-height rail runs the display's whole height, and the app picks
    /// its side after a drag, so it never docks by drop distance.
    var isEdgeRail = false
    /// True while this controller moves the panel, so a window delegate can
    /// tell its own animations apart from the user dragging.
    private(set) var isMovingPanel = false

    private weak var panel: NSPanel?
    private var pointerLocation: () -> CGPoint
    private var dockedFrame: CGRect = .zero
    /// Where the user docked the rail on its display. Layout clamps a copy
    /// of it, so fitting the rail onto a shorter stand-in display while the
    /// docked one is unplugged doesn't move it once that display is back.
    private var dockedY: CGFloat = 0
    /// The display the rail is docked on. A hidden rail sits almost entirely
    /// past its display's edge, so `panel.screen` reports whichever
    /// neighbouring display it overlaps more; the rail must keep checking the
    /// edge it was docked to.
    private var dockedDisplayID: CGDirectDisplayID?
    private var isDragging = false
    private var hideTask: Task<Void, Never>?
    private var pollTimer: Timer?
    private var moveGeneration = 0

    init(pointerLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation }) {
        self.pointerLocation = pointerLocation
    }

    func attach(to panel: NSPanel) {
        self.panel = panel
        panel.ignoresMouseEvents = !isRevealed
    }

    var isDocked: Bool { edge != nil }

    /// The display the rail is docked on, falling back to the display under
    /// the panel when that display is gone.
    var dockedScreen: NSScreen? {
        if let dockedDisplayID,
           let screen = NSScreen.screens.first(where: { Self.displayID(of: $0) == dockedDisplayID }) {
            return screen
        }
        return panel?.screen ?? NSScreen.main
    }

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        let numberKey = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[numberKey] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    // MARK: Docking

    /// Docks the rail to `edge` on `screen` at vertical position `y`.
    func dock(to edge: MagnetEdge, y: CGFloat, on screen: NSScreen, animated: Bool) {
        guard let panel else { return }
        self.edge = edge
        dockedDisplayID = Self.displayID(of: screen)
        dockedY = y
        dockedFrame = frame(size: panel.frame.size, edge: edge, on: screen)
        isRevealed = true
        move(panel, to: dockedFrame, animated: animated)
        onDockingChanged?(edge, dockedFrame, screen)
        startPolling()
        scheduleHide()
    }

    /// Leaves the rail where it is and stops the docking behaviour.
    func undock() {
        guard edge != nil else { return }
        let wasHidden = !isRevealed
        let screen = dockedScreen
        edge = nil
        dockedDisplayID = nil
        previewUntil = nil
        hideTask?.cancel()
        hideTask = nil
        stopPolling()
        if let panel {
            if wasHidden { move(panel, to: dockedFrame, animated: true) }
            isRevealed = true
            if let screen {
                onDockingChanged?(nil, dockedFrame, screen)
            }
        }
    }

    // MARK: Drag lifecycle from the panel

    func dragDidBegin() {
        isDragging = true
        hideTask?.cancel()
        hideTask = nil
    }

    func dragDidEnd() {
        isDragging = false
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        guard let snapEdge = MagnetGeometry.edge(toSnap: panel.frame, in: screen.visibleFrame) else {
            if edge != nil {
                edge = nil
                dockedDisplayID = nil
                stopPolling()
                onDockingChanged?(nil, panel.frame, screen)
            }
            return
        }
        dock(to: snapEdge, y: panel.frame.minY, on: screen, animated: true)
    }

    /// Ends a drag whose drop the app places itself, as a full-height rail's.
    func dragDidEndWithoutDocking() {
        isDragging = false
    }

    private func frame(size: CGSize, edge: MagnetEdge, on screen: NSScreen) -> CGRect {
        isEdgeRail
            ? MagnetGeometry.edgeRailFrame(width: size.width, edge: edge,
                                           screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
            : MagnetGeometry.dockedFrame(size: size, edge: edge, y: dockedY, visibleFrame: screen.visibleFrame)
    }

    /// Re-lays out a docked rail after its size or display changed, keeping
    /// it flush and keeping it hidden if it was hidden.
    func panelDidResize(to size: CGSize) {
        guard let panel, let edge, let screen = dockedScreen else { return }
        // While the docked display is unplugged the rail borrows another
        // one for layout, but it stays docked to the missing display so the
        // saved position there survives and nothing is written for the
        // stand-in.
        let isDockedDisplayPresent = dockedDisplayID == nil || Self.displayID(of: screen) == dockedDisplayID
        if dockedDisplayID == nil { dockedDisplayID = Self.displayID(of: screen) }
        dockedFrame = frame(size: size, edge: edge, on: screen)
        let target = isRevealed
            ? dockedFrame
            : MagnetGeometry.hiddenFrame(from: dockedFrame, edge: edge, screenFrame: screen.frame)
        move(panel, to: target, animated: false)
        if isDockedDisplayPresent { onDockingChanged?(edge, dockedFrame, screen) }
    }

    func screenParametersDidChange() {
        guard let panel else { return }
        panelDidResize(to: panel.frame.size)
    }

    // MARK: Reveal and hide

    /// Until when a rail shown for a Settings change stays out.
    private var previewUntil: Date?

    private func reveal(_ panel: NSPanel) {
        if !isRevealed {
            isRevealed = true
            move(panel, to: dockedFrame, animated: true)
        }
        scheduleHide()
    }

    /// Slides a hidden rail out for a moment so a change to its look can be
    /// seen, such as Opacity or Scale in Settings, then lets it hide again.
    func showBriefly(for duration: TimeInterval = 2) {
        guard let panel, edge != nil else { return }
        previewUntil = Date().addingTimeInterval(duration)
        reveal(panel)
    }

    func hide() {
        guard let panel, let edge, isRevealed, !isDragging,
              let screen = dockedScreen else { return }
        guard MagnetGeometry.pointerIsClear(of: dockedFrame, pointer: pointerLocation()), !keepsRevealed() else { return }
        if let previewUntil, previewUntil.timeIntervalSinceNow > 0 {
            scheduleHide()
            return
        }
        previewUntil = nil
        isRevealed = false
        onWillHide?()
        move(panel, to: MagnetGeometry.hiddenFrame(from: dockedFrame, edge: edge, screenFrame: screen.frame), animated: true)
    }

    /// One step of the pointer watch; exposed for tests.
    func handlePointer(at pointer: CGPoint) {
        guard !isDragging, let edge, let panel, let screen = dockedScreen else { return }
        if !isRevealed {
            if MagnetGeometry.pointerReveals(
                pointer: pointer,
                edge: edge,
                screenFrame: screen.frame,
                backingScaleFactor: screen.backingScaleFactor
            ) {
                reveal(panel)
            }
        } else if MagnetGeometry.pointerIsClear(of: dockedFrame, pointer: pointer), !keepsRevealed() {
            if hideTask == nil { scheduleHide() }
        } else {
            if dockedFrame.contains(pointer) { previewUntil = nil }
            hideTask?.cancel()
            hideTask = nil
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        let delay = max(Self.hideDelay, previewUntil?.timeIntervalSinceNow ?? 0)
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.hideTask = nil
            self.hide()
        }
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated {
                self.handlePointer(at: self.pointerLocation())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func move(_ panel: NSPanel, to frame: CGRect, animated: Bool) {
        isMovingPanel = true
        moveGeneration += 1
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(frame, display: true, animate: false)
            isMovingPanel = false
            return
        }
        // Only the newest animation may clear the flag: a hide that finishes
        // while a reveal is already sliding must not expose the reveal as a
        // user drag.
        let generation = moveGeneration
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.animationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.moveGeneration == generation else { return }
                self.isMovingPanel = false
            }
        })
    }
}
