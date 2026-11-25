import AppKit
import SwiftUI
import Testing
@testable import UsageHUD

@MainActor
@Test(arguments: [WorkKind.worktrees, .branches], [620.0, 1180.0])
func projectHeadersPinAndToggle(kind: WorkKind, width: CGFloat) throws {
    guard #available(macOS 14.0, *) else { return }
    let suite = "usaige.worktree-headers.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(InterfaceStyle.modern.rawValue, forKey: InterfaceStyle.defaultsKey)

    let projects = ["Alpha", "Beta"]
    let isWorktree = kind == .worktrees
    let facts = WorkFacts(hasWorktree: isWorktree, folderExists: isWorktree, changedFiles: 0,
                          untrackedFiles: 0, ownCommits: 1, commitsAtRisk: 1)
    let snapshot = BranchesSnapshot(
        repositories: projects.map { RepositoryInfo(id: $0, name: $0, baseRef: "main") },
        items: projects.flatMap { project in
            (1...16).map { index in
                let id = "\(project)-\(index)"
                return WorkItem(id: id, repositoryID: project, repositoryName: project, branch: id,
                                worktreePath: isWorktree ? "/fixtures/\(id)" : nil, facts: facts)
            }
        },
        notCheckedFolders: ["/fixtures/Unscanned"]
    )
    let presentation = BranchesPaperweightPresentation()
    let page = BranchesRootView(store: BranchesStore(defaults: defaults, initialSnapshot: snapshot),
                                presentation: presentation, mode: .worktrees, workKind: kind)
        .defaultAppStorage(defaults)
    let host = NSHostingView(rootView: page)
    let window = NSWindow(contentRect: CGRect(x: 40, y: 40, width: width, height: 500),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: width == 620 ? .aqua : .darkAqua)
    window.contentView = host
    window.animationBehavior = .none
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        host.layoutSubtreeIfNeeded()
    }
    settle()

    func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }
    let scroll = try #require(scrollView(in: host))
    let viewport = scroll.convert(scroll.bounds, to: nil)
    let document = try #require(scroll.documentView)

    func click(x: CGFloat, belowTop inset: CGFloat) throws {
        let point = NSPoint(x: viewport.minX + x, y: viewport.maxY - inset)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
            window.sendEvent(event)
        }
        settle()
    }
    func scrollTo(_ offset: CGFloat) {
        scroll.contentView.scroll(to: NSPoint(x: 0, y: offset))
        scroll.reflectScrolledClipView(scroll.contentView)
        settle()
    }

    // Click the words, then the empty trailing part of the same header.
    try click(x: 75, belowTop: 22)
    #expect(presentation.worktreePage.expanded == ["unscanned-projects"])
    try click(x: viewport.width - 60, belowTop: 22)
    #expect(presentation.worktreePage.expanded.isEmpty)

    // At the bottom the last project's header owns this point. Scrolling
    // back through the first project's rows hands it back to that project.
    scrollTo(document.frame.height - viewport.height)
    try click(x: 75, belowTop: 15)
    #expect(presentation.worktreePage.expanded == ["project-folded|Beta"])
    scrollTo(viewport.height * 0.75)
    try click(x: 75, belowTop: 15)
    #expect(presentation.worktreePage.expanded == ["project-folded|Alpha", "project-folded|Beta"])
    scrollTo(0)
    try click(x: 30, belowTop: 22)
    #expect(presentation.worktreePage.expanded.contains("unscanned-projects"))
}
