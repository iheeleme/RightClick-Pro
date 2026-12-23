import AppKit
import XCTest
import RightClickProCore
@testable import RightClickProAppPreview

final class CommandRunCoordinatorTests: XCTestCase {
    @MainActor
    func testBackgroundRunCreatesNoWindowAndReleasesModelOnCompletion() async {
        let client = ControlledCommandRunClient()
        let coordinator = CommandRunCoordinator(makeClient: { client })
        let request = request()
        let windowsBefore = NSApp?.windows.count ?? 0
        let finished = expectation(description: "Background command finished")

        coordinator.runInBackground(request: request) { finished.fulfill() }

        XCTAssertEqual(client.requests.map(\.id), [request.id])
        XCTAssertEqual(coordinator.activeRunCount, 1)
        XCTAssertEqual(NSApp?.windows.count ?? 0, windowsBefore)
        client.starts[0](.success(CommandRunSnapshot(id: request.id, actionID: request.actionID, status: .succeeded)))
        await fulfillment(of: [finished], timeout: 2)

        XCTAssertEqual(coordinator.activeRunCount, 0)
        XCTAssertEqual(NSApp?.windows.count ?? 0, windowsBefore)
    }

    @MainActor
    func testBackgroundRunReleasesModelWhenXPCStartFails() async {
        let client = ControlledCommandRunClient()
        let coordinator = CommandRunCoordinator(makeClient: { client })
        let finished = expectation(description: "Failed command finished")
        coordinator.runInBackground(request: request()) { finished.fulfill() }

        client.starts[0](.failure(RightClickProXPCClientError.unavailable))
        await fulfillment(of: [finished], timeout: 2)

        XCTAssertEqual(coordinator.activeRunCount, 0)
    }

    @MainActor
    func testDuplicatePendingNotificationDoesNotStartCommandTwice() async {
        let client = ControlledCommandRunClient()
        let coordinator = CommandRunCoordinator(makeClient: { client })
        let request = request()
        let finished = expectation(description: "Command finished once")
        coordinator.runInBackground(request: request) { finished.fulfill() }
        coordinator.runInBackground(request: request) { XCTFail("Duplicate callback") }

        XCTAssertEqual(client.requests.count, 1)
        client.starts[0](.success(CommandRunSnapshot(id: request.id, actionID: request.actionID, status: .succeeded)))
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(coordinator.activeRunCount, 0)
    }

    @MainActor
    func testCompletingOneCommandPreservesOtherBackgroundRuns() async {
        let client = ControlledCommandRunClient()
        let coordinator = CommandRunCoordinator(makeClient: { client })
        let first = request()
        let second = request()
        let firstFinished = expectation(description: "First command finished")
        let secondFinished = expectation(description: "Second command finished")
        coordinator.runInBackground(request: first) { firstFinished.fulfill() }
        coordinator.runInBackground(request: second) { secondFinished.fulfill() }

        client.starts[1](.success(CommandRunSnapshot(id: second.id, actionID: second.actionID, status: .failed)))
        await fulfillment(of: [secondFinished], timeout: 2)
        XCTAssertEqual(coordinator.activeRunCount, 1)

        client.starts[0](.success(CommandRunSnapshot(id: first.id, actionID: first.actionID, status: .succeeded)))
        await fulfillment(of: [firstFinished], timeout: 2)
        XCTAssertEqual(coordinator.activeRunCount, 0)
    }

    private func request() -> PendingCommandRunRequest {
        PendingCommandRunRequest(
            actionID: "run-command-copy-path",
            context: FinderContext(invocation: .container, targetDirectory: URL(fileURLWithPath: "/tmp"))
        )
    }
}

@MainActor
private final class ControlledCommandRunClient: CommandRunClient {
    var requests: [PendingCommandRunRequest] = []
    var starts: [(Result<CommandRunSnapshot, Error>) -> Void] = []

    func startCommandRun(_ request: PendingCommandRunRequest, completion: @escaping (Result<CommandRunSnapshot, Error>) -> Void) {
        requests.append(request)
        starts.append(completion)
    }

    func commandRunStatus(runID: UUID, completion: @escaping (Result<CommandRunSnapshot, Error>) -> Void) {
        XCTFail("Unexpected status polling")
    }

    func stopCommandRun(runID: UUID, completion: @escaping (Result<CommandRunSnapshot, Error>) -> Void) {
        XCTFail("Unexpected stop")
    }
}
