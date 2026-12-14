import XCTest
import RightClickProCore
@testable import RightClickProAppPreview

final class SettingsWorkflowTests: XCTestCase {
    @MainActor
    func testTemplateEditRoundTripsIntoExecutableActionAndDeletion() async throws {
        let (model, paths) = try fixture()
        let template = FileTemplate(id: "custom", title: "自定义", defaultFileName: "测试.md", contents: "原内容")
        model.upsertTemplate(template, replacing: nil)
        let edited = FileTemplate(id: "renamed", title: "更新模板", defaultFileName: "测试.md", contents: "新内容 😀")
        model.upsertTemplate(edited, replacing: template.id)
        model.saveConfig()
        XCTAssertFalse(model.hasUnsavedChanges, model.statusMessage)

        let saved = try JSONFileStore<RightClickProConfig>(url: paths.configURL).loadRequired()
        let action = try XCTUnwrap(saved.actions.first { $0.payload.templateID == edited.id })
        XCTAssertFalse(saved.actions.contains { $0.payload.templateID == template.id })
        let opener = RecordingURLOpener()
        let runner = ActionRunner(
            configProvider: FileBackedRightClickProConfigProvider(paths: paths),
            operationLog: InMemoryOperationLog(), cutClipboard: InMemoryCutClipboardStore(),
            urlOpener: opener, developerAppOpener: opener
        )
        let result = runner.run(ActionRequest(actionID: action.id, context: FinderContext(invocation: .container, targetDirectory: paths.baseURL)))
        XCTAssertEqual(result.status, .success)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(result.affectedURLs.first), encoding: .utf8), edited.contents)

        model.deleteTemplate(edited)
        model.saveConfig()
        let deleted = try JSONFileStore<RightClickProConfig>(url: paths.configURL).loadRequired()
        XCTAssertFalse(deleted.fileTemplates.contains { $0.id == edited.id })
        XCTAssertFalse(deleted.actions.contains { $0.payload.templateID == edited.id })
    }

    @MainActor
    func testDeveloperEditAndDeletePreserveMenuReferences() async throws {
        let (model, paths) = try fixture()
        let entry = DeveloperEntrypoint(id: "custom-app", title: "Custom", bundleIdentifier: "local.test.editor", targetMode: .dynamic)
        model.upsertDeveloperEntrypoint(entry, replacing: nil)
        var edited = entry
        edited.id = "renamed-app"
        edited.title = "Renamed"
        edited.targetMode = .selectedItemDirectory
        model.upsertDeveloperEntrypoint(edited, replacing: entry.id)
        model.saveConfig()
        XCTAssertFalse(model.hasUnsavedChanges, model.statusMessage)
        let saved = try JSONFileStore<RightClickProConfig>(url: paths.configURL).loadRequired()
        XCTAssertEqual(saved.developerEntrypoints.first { $0.id == edited.id }, edited)
        XCTAssertEqual(saved.actions.filter { $0.payload.developerEntrypointID == edited.id }.count, 1)
        XCTAssertFalse(saved.actions.contains { $0.payload.developerEntrypointID == entry.id })

        model.deleteDeveloperEntrypoint(edited)
        model.saveConfig()
        XCTAssertFalse(try JSONFileStore<RightClickProConfig>(url: paths.configURL).loadRequired().actions.contains { $0.payload.developerEntrypointID == edited.id })
    }

    @MainActor
    func testMenuSettingsPersistVisibilityPlacementAndEnabledState() async throws {
        let (model, paths) = try fixture()
        let template = FileTemplate(id: "menu-template", title: "Menu", defaultFileName: "menu.txt", contents: "")
        model.upsertTemplate(template, replacing: nil)
        let id = try XCTUnwrap(model.config.actions.first { $0.payload.templateID == template.id }?.id)
        model.setActionPlacement(.rootMenu, actionID: id)
        model.toggleActionVisibility(.selection, actionID: id)
        model.toggleActionVisibility(.container, actionID: id)
        model.saveConfig()
        XCTAssertFalse(model.hasUnsavedChanges, model.statusMessage)
        let context = FinderContext(invocation: .selection, targetDirectory: paths.baseURL)
        var saved = try JSONFileStore<RightClickProConfig>(url: paths.configURL).loadRequired()
        XCTAssertTrue(MenuBuilder().buildMenu(config: saved, context: context).rootItems.contains { $0.actionID == id })
        XCTAssertFalse(MenuBuilder().buildMenu(config: saved, context: FinderContext(invocation: .container, targetDirectory: paths.baseURL)).rootItems.contains { $0.actionID == id })

        model.toggleActionVisibility(.selection, actionID: id)
        XCTAssertEqual(model.config.actions.first { $0.id == id }?.visibility, [.selection])
        model.setActionEnabled(false, actionID: id)
        model.saveConfig()
        saved = try JSONFileStore<RightClickProConfig>(url: paths.configURL).loadRequired()
        XCTAssertFalse(MenuBuilder().buildMenu(config: saved, context: context).rootItems.contains { $0.actionID == id })
    }

    @MainActor
    func testDirectoryDisableEnableAndDeleteUpdateAllThreeActions() async throws {
        let (model, paths) = try fixture()
        let id = try XCTUnwrap(model.bookmarks.bookmarks.first?.id)
        model.setDirectoryBookmarkEnabled(false, bookmarkID: id)
        var saved = try JSONFileStore<RightClickProConfig>(url: paths.configURL).loadRequired()
        XCTAssertFalse(saved.shortcutDirectoryIDs.contains(id))
        XCTAssertTrue(saved.actions.filter { $0.payload.directoryID == id }.allSatisfy { !$0.isEnabled })
        model.setDirectoryBookmarkEnabled(true, bookmarkID: id)
        saved = try JSONFileStore<RightClickProConfig>(url: paths.configURL).loadRequired()
        XCTAssertEqual(saved.actions.filter { $0.payload.directoryID == id && $0.isEnabled }.count, 3)
        model.deleteDirectoryBookmark(bookmarkID: id)
        saved = try JSONFileStore<RightClickProConfig>(url: paths.configURL).loadRequired()
        XCTAssertFalse(saved.actions.contains { $0.payload.directoryID == id })
        XCTAssertNil(try JSONFileStore<DirectoryBookmarkCatalog>(url: paths.bookmarksURL).loadRequired().bookmark(id: id))
    }

    @MainActor
    private func fixture() throws -> (SettingsViewModel, RightClickProStoragePaths) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RightClickSettingsWorkflow-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let paths = RightClickProStoragePaths(baseURL: directory)
        let model = SettingsViewModel(paths: paths, commandSecretStore: InMemoryCommandSecretStore())
        model.loadOrBootstrap()
        return (model, paths)
    }
}
