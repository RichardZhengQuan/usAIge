import Foundation
import XCTest
@testable import usAIge_iOS

final class BackgroundRefreshCoordinatorTests: XCTestCase {
    private let schedulerQueue = DispatchQueue(label: "usAIge.tests.background-refresh")

    func testRefreshLaunchedOffMainCompletesOnce() async {
        let completed = expectation(description: "Refresh completed")
        let launched = expectation(description: "Launch handler returned")
        let task = RefreshTaskSpy { completed.fulfill() }
        defer { task.expirationHandler = nil }

        schedulerQueue.async {
            dispatchPrecondition(condition: .notOnQueue(.main))
            BackgroundRefreshCoordinator.handleLaunch(task)
            launched.fulfill()
        }
        await fulfillment(of: [launched, completed], timeout: 10)

        // A timeout already queued when refresh finished must not complete it again.
        let expired = expectation(description: "Late expiration returned")
        schedulerQueue.async {
            defer { expired.fulfill() }
            guard let expire = task.expirationHandler else {
                return XCTFail("Expected the captured expiration handler")
            }
            expire()
        }
        await fulfillment(of: [expired], timeout: 5)
        XCTAssertEqual(task.results.count, 1)
    }

    @MainActor
    func testExpirationCompletesImmediatelyWhileMainActorIsBusy() {
        let task = RefreshTaskSpy()
        defer { task.expirationHandler = nil }
        let delivered = DispatchSemaphore(value: 0)
        schedulerQueue.async {
            defer { delivered.signal() }
            dispatchPrecondition(condition: .notOnQueue(.main))
            BackgroundRefreshCoordinator.handleLaunch(task)
            guard let expire = task.expirationHandler else {
                return XCTFail("Launch must install the expiration handler before returning")
            }
            expire()
            XCTAssertEqual(task.results, [false])
        }

        // Keep the normal refresh queued until the scheduler's expiration callback returns.
        XCTAssertEqual(delivered.wait(timeout: .now() + 5), .success)
    }
}

private final class RefreshTaskSpy: BackgroundRefreshTask, @unchecked Sendable {
    private let lock = NSLock()
    private let didComplete: @Sendable () -> Void
    private var handler: (() -> Void)?
    private var completions: [Bool] = []

    init(didComplete: @escaping @Sendable () -> Void = {}) {
        self.didComplete = didComplete
    }

    var expirationHandler: (() -> Void)? {
        get { lock.withLock { handler } }
        set { lock.withLock { handler = newValue } }
    }

    var results: [Bool] { lock.withLock { completions } }

    func setTaskCompleted(success: Bool) {
        lock.withLock { completions.append(success) }
        didComplete()
    }
}
