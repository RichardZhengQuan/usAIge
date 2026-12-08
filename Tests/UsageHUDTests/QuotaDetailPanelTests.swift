import AppKit
import SwiftUI
import Testing
@testable import UsageHUD

@Suite struct QuotaDetailPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1_000, height: 800)
    private let size = CGSize(width: 260, height: 120)

    @Test func opensToTheRightOfTheRailWhenItFits() {
        let placement = QuotaDetailPlacement(
            cardSize: size,
            rail: CGRect(x: 20, y: 200, width: 84, height: 400),
            rowMidY: 400,
            visibleFrame: screen
        )
        #expect(placement.cardFrame.minX == 104 + QuotaDetailPlacement.gap)
        #expect(placement.cardFrame.midY == 400)
        #expect(placement.arrowEdge == .leading)
        #expect(placement.arrowOffset == 0)
    }

    @Test func opensToTheLeftWhenTheRailIsAtTheRightEdge() {
        let placement = QuotaDetailPlacement(
            cardSize: size,
            rail: CGRect(x: 916, y: 200, width: 84, height: 400),
            rowMidY: 400,
            visibleFrame: screen
        )
        #expect(placement.cardFrame.maxX == 916 - QuotaDetailPlacement.gap)
        #expect(placement.arrowEdge == .trailing)
    }

    @Test func staysOnScreenAndStillPointsAtRowsNearTheScreenEnds() {
        let rail = CGRect(x: 20, y: 0, width: 84, height: 800)
        let top = QuotaDetailPlacement(cardSize: size, rail: rail, rowMidY: 790, visibleFrame: screen)
        let bottom = QuotaDetailPlacement(cardSize: size, rail: rail, rowMidY: 10, visibleFrame: screen)
        #expect(top.cardFrame.maxY == screen.maxY)
        #expect(bottom.cardFrame.minY == screen.minY)
        // A row above the card's centre points up, which is negative in view coordinates.
        #expect(top.arrowOffset == -50)
        #expect(bottom.arrowOffset == 50)
    }

    @Test func theArrowExtendsOnlyTowardTheRail() {
        let rect = CGRect(x: 0, y: 0, width: 278, height: 120)
        let leading = QuotaDetailCardShape(arrowEdge: .leading, arrowOffset: 0).path(in: rect).boundingRect
        let trailing = QuotaDetailCardShape(arrowEdge: .trailing, arrowOffset: 0).path(in: rect).boundingRect
        #expect(leading.minX < QuotaDetailCardShape.arrowLength)
        #expect(leading.maxX <= rect.maxX - QuotaDetailCardShape.arrowLength + 0.5)
        #expect(trailing.maxX > rect.maxX - QuotaDetailCardShape.arrowLength)
        #expect(trailing.minX >= QuotaDetailCardShape.arrowLength - 0.5)
    }

    @Test func aFarAwayRowCannotPushTheArrowOffTheCard() {
        let rect = CGRect(x: 0, y: 0, width: 278, height: 120)
        let bounds = QuotaDetailCardShape(arrowEdge: .leading, arrowOffset: 1_000).path(in: rect).boundingRect
        #expect(bounds.maxY <= rect.maxY + 0.5)
        #expect(bounds.minY >= rect.minY - 0.5)
    }
}

@Suite struct RailMotionTests {
    @Test func breathingFollowsTheKeyframesAndRepeats() {
        let step = AgentBreathingMotion.keyframeDuration
        #expect(abs(AgentBreathingMotion.thickness(at: 0) - 4) < 0.001)
        #expect(abs(AgentBreathingMotion.thickness(at: step) - 2) < 0.001)
        #expect(abs(AgentBreathingMotion.thickness(at: step * 2) - 4) < 0.001)
        #expect(abs(AgentBreathingMotion.thickness(at: step * 3) - 6) < 0.001)
        #expect(abs(AgentBreathingMotion.thickness(at: step * 4) - 4) < 0.001)
        #expect(abs(AgentBreathingMotion.thickness(at: step * 40 + step) - 2) < 0.001)
    }

    @Test func breathingStaysWithinItsLimits() {
        for tick in 0..<400 {
            let thickness = AgentBreathingMotion.thickness(at: Double(tick) * 0.05)
            #expect(thickness >= AgentBreathingMotion.minimumThickness - 0.001)
            #expect(thickness <= AgentBreathingMotion.maximumThickness + 0.001)
        }
    }

    @Test func criticalPulseEasesBetweenItsLimits() {
        #expect(abs(CriticalPulseMotion.value(at: 0)) < 0.001)
        #expect(abs(CriticalPulseMotion.value(at: CriticalPulseMotion.period / 2) - 1) < 0.001)
        #expect(abs(CriticalPulseMotion.value(at: CriticalPulseMotion.period)) < 0.001)
    }
}

@MainActor
@Suite struct QuotaDetailPanelControllerTests {
    private func makeRail() -> NSPanel {
        NSPanel(
            contentRect: CGRect(x: 100, y: 100, width: 84, height: 300),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
    }

    private func snapshot(id: String) -> QuotaSnapshot {
        QuotaSnapshot(
            id: id,
            displayName: Fixtures.codexSnapshot.displayName,
            usedPercent: 25,
            remainingPercent: 75,
            resetAt: Fixtures.codexSnapshot.resetAt,
            windowDurationMinutes: 300,
            planType: nil,
            updatedAt: Fixtures.codexSnapshot.updatedAt
        )
    }

    @Test func reusesOnePanelForEveryHover() throws {
        let rail = makeRail()
        let controller = QuotaDetailPanelController(rail: { rail })

        controller.show(RailQuotaRow(snapshot: snapshot(id: "a")), rowFrame: CGRect(x: 4, y: 10, width: 76, height: 80))
        let first = controller.panel
        #expect(first != nil)
        #expect(first?.parent === rail)

        for id in ["b", "c", "a"] {
            controller.hide(rowID: try #require(controller.shownRowID))
            #expect(first?.parent == nil)
            controller.show(RailQuotaRow(snapshot: snapshot(id: id)), rowFrame: CGRect(x: 4, y: 10, width: 76, height: 80))
            #expect(controller.panel === first)
        }
    }

    @Test func aLateHoverCannotReopenADetailWhileTheRailHides() throws {
        let rail = makeRail()
        let controller = QuotaDetailPanelController(rail: { rail })
        let row = RailQuotaRow(snapshot: snapshot(id: "a"))
        controller.show(row, rowFrame: .zero)
        let panel = try #require(controller.panel)
        #expect(panel.parent === rail)

        rail.ignoresMouseEvents = true
        controller.dismiss()
        controller.show(row, rowFrame: .zero)
        #expect(controller.shownRowID == nil)
        #expect(panel.parent == nil)
        #expect(panel.ignoresMouseEvents)

        rail.ignoresMouseEvents = false
        controller.show(row, rowFrame: .zero)
        #expect(controller.shownRowID == row.id)
        #expect(panel.parent === rail)
        controller.dismiss()
    }

    @Test func railAndHoverCardCanJoinAnotherAppsFullScreenSpaceWithoutTakingFocus() throws {
        let rail = HUDPanel(contentView: NSView(frame: CGRect(x: 0, y: 0, width: 84, height: 300)))
        let controller = QuotaDetailPanelController(rail: { rail })
        controller.showLiveWork(rowFrame: CGRect(x: 4, y: 10, width: 76, height: 80), history: ResourceTrendHistory(interval: LiveWorkMonitor.backgroundInterval))
        defer { controller.hide(rowID: .liveWork) }
        let detail = try #require(controller.panel)
        #expect(detail.parent === rail)
        for panel in [rail as NSPanel, detail] {
            #expect(panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]))
            #expect(panel.styleMask.contains(.nonactivatingPanel))
            #expect(panel.isFloatingPanel)
            #expect(!panel.hidesOnDeactivate)
            #expect(panel.level == .floating)
            #expect(panel.level.rawValue < NSWindow.Level.mainMenu.rawValue)
        }
    }

    @Test func cpuHoverReusesThePanelAndOpensCPU() throws {
        let rail = makeRail()
        let controller = QuotaDetailPanelController(rail: { rail })
        let monitor = SystemCPUMonitor(read: { nil })
        var openedCPU = false
        controller.openCPU = { openedCPU = true }
        controller.showLiveWork(rowFrame: .zero, history: ResourceTrendHistory(interval: LiveWorkMonitor.backgroundInterval))
        let first = try #require(controller.panel)
        controller.showCPU(rowFrame: .zero, monitor: monitor)
        controller.hide(rowID: .liveWork)
        controller.update([])
        #expect(controller.shownRowID == .cpu)
        #expect(controller.panel === first)
        controller.openShownDetails()
        #expect(openedCPU)
        #expect(controller.shownRowID == nil)
    }

    @Test func openResourceCardsKeepTheirTenMinuteHistoryWhenReadingsUpdate() throws {
        let rail = makeRail()
        let controller = QuotaDetailPanelController(rail: { rail })
        let memoryHistory = ResourceTrendHistory(interval: LiveWorkMonitor.backgroundInterval)
        let diskHistory = ResourceTrendHistory(interval: LiveWorkMonitor.diskInterval)
        let memory = SystemMemoryUsage(capacityBytes: 32_000_000_000, usedBytes: 20_000_000_000)
        controller.showLiveWork(rowFrame: .zero, history: memoryHistory)
        let host = try #require(controller.panel?.contentView as? NSHostingView<AppLanguageEnvironment<RailDetailCard>>)
        controller.update(liveWork: LiveWorkSummary(), memory: memory)
        guard case let .liveWork(_, reading, retained) = host.rootView.content.content else {
            Issue.record("Expected the Memory detail card")
            return
        }
        #expect(reading == memory && retained === memoryHistory)
        let disk = DiskSpace(totalBytes: 500_000_000_000, availableBytes: 90_000_000_000)
        controller.showStorage(rowFrame: .zero, disk: nil, breakdown: nil, history: diskHistory)
        defer { controller.hide(rowID: .storage) }
        controller.update(disk: disk)
        diskHistory.record(bytes: disk.availableBytes, at: Date())
        guard case let .storage(diskReading, _, retainedDisk) = host.rootView.content.content else {
            Issue.record("Expected the Storage detail card")
            return
        }
        #expect(diskReading == disk && retainedDisk === diskHistory)
        #expect(retainedDisk.samples.last?.value == Double(disk.availableBytes))
        #expect(retainedDisk.domain.upperBound.timeIntervalSince(retainedDisk.domain.lowerBound) == 600)
    }

    @Test func aLateExitFromThePreviousRowDoesNotHideTheNewOne() {
        let rail = makeRail()
        let controller = QuotaDetailPanelController(rail: { rail })

        controller.show(RailQuotaRow(snapshot: snapshot(id: "a")), rowFrame: .zero)
        controller.show(RailQuotaRow(snapshot: snapshot(id: "b")), rowFrame: .zero)
        controller.hide(rowID: .limit("a"))

        #expect(controller.shownRowID == .limit("b"))
        #expect(controller.panel?.parent === rail)
    }

    @Test func removingOneLimitKeepsTheToolsCardOpen() throws {
        let rail = makeRail()
        let controller = QuotaDetailPanelController(rail: { rail })
        let primary = snapshot(id: "a")
        let other = snapshot(id: "b")
        let rows = RailQuotaRow.rows(for: [primary, other], style: .modern)
        let row = try #require(rows.first)
        controller.show(row, rowFrame: .zero)
        defer { controller.hide(rowID: row.id) }
        let panel = try #require(controller.panel)

        controller.update(RailQuotaRow.rows(for: [other], style: .modern))

        #expect(controller.shownRowID == row.id)
        #expect(panel.parent === rail)
        let hosting = try #require(panel.contentView as? NSHostingView<AppLanguageEnvironment<RailDetailCard>>)
        let card = hosting.rootView.content
        guard case let .quota(current, _, _, _) = card.content else {
            Issue.record("The panel should still show quota details")
            return
        }
        #expect(current.id == other.id)
    }

    @Test func hidesWhenTheShownRowLeavesTheRail() {
        let rail = makeRail()
        let controller = QuotaDetailPanelController(rail: { rail })

        controller.show(RailQuotaRow(snapshot: snapshot(id: "a")), rowFrame: .zero)
        controller.update([RailQuotaRow(snapshot: snapshot(id: "a")), RailQuotaRow(snapshot: snapshot(id: "b"))])
        #expect(controller.shownRowID == .limit("a"))

        controller.update([RailQuotaRow(snapshot: snapshot(id: "b"))])
        #expect(controller.shownRowID == nil)
        #expect(controller.panel?.parent == nil)
    }
}
