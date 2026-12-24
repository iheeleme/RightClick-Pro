import XCTest
@testable import RightClickProCore

final class FinderSyncScopeTests: XCTestCase {
    func testSyncRootsUseGlobalRoot() {
        let roots = FinderSyncScope.syncRoots()

        XCTAssertEqual(roots.map(\.path), ["/"])
    }

    func testMountedVolumesIncludeLocalSMBMountsAndDropUnmountedRoots() {
        let usb = URL(fileURLWithPath: "/Volumes/USB")
        let share = URL(fileURLWithPath: "/Volumes/Shared Files")
        let roots = FinderSyncScope.syncRoots(mountedVolumes: [.init(fileURLWithPath: "/"), usb, share, usb])
        XCTAssertEqual(roots.map(\.path), ["/", usb.path, share.path])
        XCTAssertEqual(FinderSyncScope.syncRoots(mountedVolumes: [share]).map(\.path), ["/", share.path])
    }

    func testGlobalScopeAcceptsAnyFinderContext() {
        let context = FinderContext(
            invocation: .selection,
            targetDirectory: URL(fileURLWithPath: "/System"),
            selectedItems: [URL(fileURLWithPath: "/Users/test/Desktop/file.txt")]
        )

        XCTAssertTrue(FinderSyncScope.contextIsInGlobalScope(context))
    }
}
