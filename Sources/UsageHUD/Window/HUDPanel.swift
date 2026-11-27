import AppKit

final class HUDPanel: NSPanel {
    /// The rail and its detail card belong to the Space the user is working in,
    /// including a full-screen Space owned by another application.
    static var overlayCollectionBehavior: NSWindow.CollectionBehavior {
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        if #available(macOS 13.0, *) { behavior.insert(.canJoinAllApplications) }
        return behavior
    }

    private static let dragThreshold: CGFloat = 3
    private var dragStartPointerLocation: CGPoint?
    private var dragStartWindowOrigin: CGPoint?
    private var isDraggingContent = false
    /// Reports the start (true) and end (false) of a drag by the user.
    var onDragStateChanged: ((Bool) -> Void)?
    /// A full-height rail only moves between the display's sides.
    var dragsHorizontallyOnly = false
    /// How far the last drag moved the panel, read when it ends.
    private(set) var lastDragTranslation: CGSize = .zero

    init(contentView: NSView) {
        super.init(
            contentRect: CGRect(origin: .zero, size: HUDMetrics.messageSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.contentView = contentView
        level = .floating
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        isMovableByWindowBackground = false
        animationBehavior = .utilityWindow
        collectionBehavior = Self.overlayCollectionBehavior
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// A docked rail slides past the screen edge on purpose; AppKit must not
    /// pull it back on screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            lastDragTranslation = .zero
            dragStartPointerLocation = screenLocation(for: event)
            dragStartWindowOrigin = frame.origin
            isDraggingContent = false

        case .leftMouseDragged:
            guard let pointerStart = dragStartPointerLocation,
                  let windowStart = dragStartWindowOrigin else {
                break
            }

            let pointerLocation = screenLocation(for: event)
            let translation = CGSize(
                width: pointerLocation.x - pointerStart.x,
                height: dragsHorizontallyOnly ? 0 : pointerLocation.y - pointerStart.y
            )
            if !isDraggingContent {
                isDraggingContent = hypot(translation.width, translation.height) >= Self.dragThreshold
                if isDraggingContent { onDragStateChanged?(true) }
            }
            if isDraggingContent {
                lastDragTranslation = translation
                setFrameOrigin(
                    PanelPositioner.draggedOrigin(
                        startingAt: windowStart,
                        translation: translation
                    )
                )
                return
            }

        case .leftMouseUp:
            defer {
                dragStartPointerLocation = nil
                dragStartWindowOrigin = nil
                isDraggingContent = false
            }
            if isDraggingContent {
                onDragStateChanged?(false)
                return
            }

        default:
            break
        }

        super.sendEvent(event)
    }

    private func screenLocation(for event: NSEvent) -> CGPoint {
        convertPoint(toScreen: event.locationInWindow)
    }
}
