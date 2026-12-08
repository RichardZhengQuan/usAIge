import AppKit

/// AppKit presents the status item's menu on click.
@MainActor
final class MenuBarIconController: NSResponder, NSMenuDelegate {
    struct Item {
        let button: NSButton
        let setMenu: @MainActor (NSMenu?) -> Void
        let remove: @MainActor () -> Void
    }
    private var item: Item?
    private let openWindow: () -> Void
    private let showPanel: () -> Void
    private let refresh: () -> Void
    private let openSettings: () -> Void
    private let checkForUpdates: () -> Void
    private let makeItem: @MainActor () -> Item?

    init(
        openWindow: @escaping () -> Void,
        showPanel: @escaping () -> Void,
        refresh: @escaping () -> Void,
        openSettings: @escaping () -> Void,
        checkForUpdates: @escaping () -> Void,
        makeItem: @escaping @MainActor () -> Item? = MenuBarIconController.systemItem
    ) {
        self.openWindow = openWindow
        self.showPanel = showPanel
        self.refresh = refresh
        self.openSettings = openSettings
        self.checkForUpdates = checkForUpdates
        self.makeItem = makeItem
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func systemItem() -> Item? {
        let bar = NSStatusBar.system
        let statusItem = bar.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else {
            bar.removeStatusItem(statusItem)
            return nil
        }
        return Item(button: button, setMenu: { statusItem.menu = $0 },
                    remove: { bar.removeStatusItem(statusItem) })
    }

    func setVisible(_ visible: Bool) {
        guard visible != (item != nil) else { return }
        if !visible {
            item?.setMenu(nil)
            item?.remove()
            item = nil
            return
        }

        guard let item = makeItem() else { return }
        self.item = item
        let button = item.button
        button.image = Self.gaugeImage
        button.imagePosition = .imageOnly
        button.setAccessibilityLabel("usAIge")
        item.setMenu(makeMenu())
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "usAIge")
        menu.addItem(withTitle: "Open usAIge", action: #selector(openMainWindow),
                     keyEquivalent: "0").target = self
        menu.addItem(withTitle: "Show Floating Panel", action: #selector(showFloatingPanel),
                     keyEquivalent: "").target = self
        menu.addItem(withTitle: "Refresh", action: #selector(refreshReadings),
                     keyEquivalent: "r").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettingsWindow),
                     keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Check for Updates", action: #selector(checkForSoftwareUpdates),
                     keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit usAIge", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q").target = NSApplication.shared
        for item in menu.items where !item.isSeparatorItem { item.representedObject = item.title }
        menu.delegate = self
        menuNeedsUpdate(menu)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items {
            if let key = item.representedObject as? String { item.title = AppLanguage.text(key) }
        }
        if let button = item?.button {
            button.toolTip = AppLanguage.text("Click for the usAIge menu.")
            button.setAccessibilityHelp(button.toolTip)
        }
    }

    @objc private func openMainWindow() { openWindow() }
    @objc private func showFloatingPanel() { showPanel() }
    @objc private func refreshReadings() { refresh() }
    @objc private func openSettingsWindow() { openSettings() }
    @objc private func checkForSoftwareUpdates() {
        openSettings()
        checkForUpdates()
    }

    /// A monochrome rendering of the app icon's usage arc, needle and limit.
    static let gaugeImage: NSImage = {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            NSColor.black.setStroke()
            let arc = NSBezierPath()
            arc.lineCapStyle = .round
            arc.lineWidth = 3.1
            arc.move(to: NSPoint(x: 2.3, y: 11.2))
            arc.curve(to: NSPoint(x: 13, y: 4.8),
                      controlPoint1: NSPoint(x: 3, y: 5.8), controlPoint2: NSPoint(x: 7.8, y: 2.8))
            arc.stroke()

            let limit = NSBezierPath()
            limit.lineCapStyle = .round
            limit.lineWidth = 2.8
            limit.move(to: NSPoint(x: 17.2, y: 9.7))
            limit.curve(to: NSPoint(x: 17.2, y: 14.7),
                        controlPoint1: NSPoint(x: 17.8, y: 11.3), controlPoint2: NSPoint(x: 17.8, y: 13.1))
            limit.stroke()

            NSColor.black.setFill()
            let needle = NSBezierPath()
            needle.move(to: NSPoint(x: 12.4, y: 8.3))
            needle.line(to: NSPoint(x: 11.7, y: 13.1))
            needle.curve(to: NSPoint(x: 9.1, y: 12),
                         controlPoint1: NSPoint(x: 11.3, y: 15), controlPoint2: NSPoint(x: 8.1, y: 13.9))
            needle.close()
            needle.fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
