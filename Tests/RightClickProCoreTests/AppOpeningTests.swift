import XCTest
@testable import RightClickProCore

final class AppOpeningTests: XCTestCase {
    func testDesktopWorkspaceLinksPreserveSpecialCharactersAndUseParentForFiles() throws {
        let folder = try temporaryDirectory().appendingPathComponent("中文 +&?#%=", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let file = folder.appendingPathComponent("Example.swift")
        try Data().write(to: file)
        for (id, prefix, key) in [
            ("dev.zcode.app", "zcode://workspace/open", "path"),
            ("ai.opencode.desktop", "opencode://open-project", "directory")
        ] {
            let app = try fakeApp(named: "Renamed", executablePaths: [])
            let entry = DeveloperEntrypoint(id: "custom", title: "Terminal", bundleIdentifier: id)
            for target in [folder, file] {
                let plan = DeveloperAppOpenPlanner.plan(for: entry, targetURL: target, appURL: app)
                guard case .workspaceLink(let application, let link) = plan else {
                    return XCTFail("Expected a targeted desktop URL")
                }
                XCTAssertEqual(application, app)
                XCTAssertTrue(link.absoluteString.hasPrefix(prefix + "?"))
                XCTAssertFalse(link.absoluteString.contains("+"))
                XCTAssertEqual(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
                               [URLQueryItem(name: key, value: folder.path)])
            }
        }
    }

    func testAntigravityResolvesClosestRegisteredProjectAndIgnoresSimilarNames() throws {
        let base = try temporaryDirectory()
        let projects = base.appendingPathComponent("projects")
        let parent = base.appendingPathComponent("Project + 中文", isDirectory: true)
        let nested = parent.appendingPathComponent("child", isDirectory: true)
        for directory in [projects, nested] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        for (id, resource) in [
            ("parent", ["folderUri": parent.absoluteString] as [String: Any]),
            ("child", ["gitFolder": ["folderUri": nested.absoluteString]] as [String: Any])
        ] {
            let json: [String: Any] = ["id": id, "projectResources": ["resources": [resource]]]
            try JSONSerialization.data(withJSONObject: json).write(to: projects.appendingPathComponent("\(id).json"))
        }
        try Data("invalid".utf8).write(to: projects.appendingPathComponent("broken.json"))
        let entry = DeveloperEntrypoint(id: "custom", title: "AG", bundleIdentifier: "com.google.antigravity")
        let app = try fakeApp(named: "Antigravity", executablePaths: [])
        func plan(_ target: URL) -> DeveloperAppOpenPlan {
            DeveloperAppOpenPlanner.plan(for: entry, targetURL: target, appURL: app, antigravityProjects: projects)
        }
        let file = nested.appendingPathComponent("main.swift")
        try Data().write(to: file)
        for (target, id) in [(parent, "parent"), (nested, "child"), (file, "child")] {
            let url = try XCTUnwrap(URL(string: "antigravity://open?project=\(id)"))
            XCTAssertEqual(plan(target), .workspaceLink(appURL: app, link: url))
        }
        XCTAssertEqual(plan(base.appendingPathComponent("Project + 中文2")), .registerAntigravityProject(appURL: app))
    }

    func testCodexUsesBundledAppCLIWithWorkspaceDirectory() throws {
        let appURL = try fakeApp(named: "Codex", executablePaths: ["Contents/Resources/codex"])
        let workspaceURL = try temporaryDirectory()
        let entrypoint = DeveloperEntrypoint(
            id: "developer-codex",
            title: "在 Codex 打开",
            bundleIdentifier: "com.openai.codex"
        )

        let plan = DeveloperAppOpenPlanner.plan(for: entrypoint, targetURL: workspaceURL, appURL: appURL)

        XCTAssertEqual(
            plan,
            .workspaceCommand(
                DeveloperWorkspaceOpenPlan(
                    executableURL: appURL.appendingPathComponent("Contents/Resources/codex"),
                    arguments: ["app", workspaceURL.path]
                )
            )
        )
    }

    func testWorkspaceOpenersUseParentDirectoryForFileTargets() throws {
        let appURL = try fakeApp(named: "Codex", executablePaths: ["Contents/Resources/codex"])
        let workspaceURL = try temporaryDirectory()
        let fileURL = workspaceURL.appendingPathComponent("README.md")
        try "# Test\n".write(to: fileURL, atomically: true, encoding: .utf8)
        let entrypoint = DeveloperEntrypoint(
            id: "developer-codex",
            title: "在 Codex 打开",
            bundleIdentifier: "com.openai.codex"
        )

        let plan = DeveloperAppOpenPlanner.plan(for: entrypoint, targetURL: fileURL, appURL: appURL)

        XCTAssertEqual(
            plan,
            .workspaceCommand(
                DeveloperWorkspaceOpenPlan(
                    executableURL: appURL.appendingPathComponent("Contents/Resources/codex"),
                    arguments: ["app", workspaceURL.path]
                )
            )
        )
    }

    func testTerminalUsesParentDirectoryForFileTargets() throws {
        let appURL = try fakeApp(named: "Terminal", executablePaths: [])
        let workspaceURL = try temporaryDirectory()
        let fileURL = workspaceURL.appendingPathComponent("README.md")
        try "# Test\n".write(to: fileURL, atomically: true, encoding: .utf8)
        let entrypoint = DeveloperEntrypoint(
            id: "developer-terminal",
            title: "在 Terminal 打开",
            bundleIdentifier: "com.apple.Terminal"
        )

        let plan = DeveloperAppOpenPlanner.plan(for: entrypoint, targetURL: fileURL, appURL: appURL)

        guard case .application(let plannedAppURL, let targetURL) = plan else {
            return XCTFail("Expected Terminal to open through NSWorkspace application plan")
        }
        XCTAssertEqual(plannedAppURL, appURL)
        XCTAssertEqual(targetURL.standardizedFileURL.path, workspaceURL.standardizedFileURL.path)
    }

    func testVSCodeFamilyAppsUseBundledEditorCLI() throws {
        let cases: [(String, String, String)] = [
            ("Antigravity", "com.google.antigravity", "Contents/Resources/app/bin/antigravity"),
            ("Visual Studio Code", "com.microsoft.VSCode", "Contents/Resources/app/bin/code"),
            ("Cursor", "com.todesktop.230313mzl4w4u92", "Contents/Resources/app/bin/cursor"),
            ("Windsurf", "com.exafunction.windsurf", "Contents/Resources/app/bin/windsurf"),
            ("Trae", "com.trae.app", "Contents/Resources/app/bin/trae")
        ]

        for (appName, bundleIdentifier, executablePath) in cases {
            let appURL = try fakeApp(named: appName, executablePaths: [executablePath])
            let workspaceURL = try temporaryDirectory()
            let entrypoint = DeveloperEntrypoint(
                id: "developer-\(appName.lowercased())",
                title: "在 \(appName) 打开",
                bundleIdentifier: bundleIdentifier
            )

            let plan = DeveloperAppOpenPlanner.plan(for: entrypoint, targetURL: workspaceURL, appURL: appURL)

            XCTAssertEqual(
                plan,
                .workspaceCommand(
                    DeveloperWorkspaceOpenPlan(
                        executableURL: appURL.appendingPathComponent(executablePath),
                        arguments: [workspaceURL.path]
                    )
                ),
                appName
            )
        }
    }

    func testJetBrainsAppsUseProductSpecificLauncher() throws {
        let cases: [(String, String, String)] = [
            ("IntelliJ IDEA", "com.jetbrains.intellij", "Contents/MacOS/idea"),
            ("WebStorm", "com.jetbrains.WebStorm", "Contents/MacOS/webstorm"),
            ("PyCharm", "com.jetbrains.PyCharm", "Contents/MacOS/pycharm")
        ]

        for (appName, bundleIdentifier, executablePath) in cases {
            let appURL = try fakeApp(named: appName, executablePaths: [executablePath])
            let workspaceURL = try temporaryDirectory()
            let entrypoint = DeveloperEntrypoint(
                id: "developer-\(appName.lowercased())",
                title: "在 \(appName) 打开",
                bundleIdentifier: bundleIdentifier
            )

            let plan = DeveloperAppOpenPlanner.plan(for: entrypoint, targetURL: workspaceURL, appURL: appURL)

            XCTAssertEqual(
                plan,
                .workspaceCommand(
                    DeveloperWorkspaceOpenPlan(
                        executableURL: appURL.appendingPathComponent(executablePath),
                        arguments: [workspaceURL.path]
                    )
                ),
                appName
            )
        }
    }

    func testSublimeUsesBundledCLIAndUnknownAppsFallBackToNSWorkspace() throws {
        let sublimeURL = try fakeApp(named: "Sublime Text", executablePaths: ["Contents/SharedSupport/bin/subl"])
        let workspaceURL = try temporaryDirectory()
        let sublimeEntrypoint = DeveloperEntrypoint(
            id: "developer-sublime",
            title: "在 Sublime Text 打开",
            bundleIdentifier: "com.sublimetext.4"
        )

        let sublimePlan = DeveloperAppOpenPlanner.plan(for: sublimeEntrypoint, targetURL: workspaceURL, appURL: sublimeURL)

        XCTAssertEqual(
            sublimePlan,
            .workspaceCommand(
                DeveloperWorkspaceOpenPlan(
                    executableURL: sublimeURL.appendingPathComponent("Contents/SharedSupport/bin/subl"),
                    arguments: [workspaceURL.path]
                )
            )
        )

        let unknownURL = try fakeApp(named: "Unknown Editor", executablePaths: [])
        let unknownEntrypoint = DeveloperEntrypoint(
            id: "developer-unknown",
            title: "在 Unknown 打开",
            bundleIdentifier: "com.example.Unknown"
        )

        XCTAssertEqual(
            DeveloperAppOpenPlanner.plan(for: unknownEntrypoint, targetURL: workspaceURL, appURL: unknownURL),
            .application(appURL: unknownURL, targetURL: workspaceURL)
        )
    }

    func testOtherDocumentedEditorCLIsUseKnownLaunchers() throws {
        let cases: [(String, String, String)] = [
            ("Zed", "dev.zed.zed", "Contents/MacOS/cli"),
            ("TextMate", "com.macromates.TextMate", "Contents/Resources/mate"),
            ("Nova", "com.panic.Nova", "Contents/SharedSupport/bin/nova")
        ]

        for (appName, bundleIdentifier, executablePath) in cases {
            let appURL = try fakeApp(named: appName, executablePaths: [executablePath])
            let workspaceURL = try temporaryDirectory()
            let entrypoint = DeveloperEntrypoint(
                id: "developer-\(appName.lowercased())",
                title: "在 \(appName) 打开",
                bundleIdentifier: bundleIdentifier
            )

            let plan = DeveloperAppOpenPlanner.plan(for: entrypoint, targetURL: workspaceURL, appURL: appURL)

            XCTAssertEqual(
                plan,
                .workspaceCommand(
                    DeveloperWorkspaceOpenPlan(
                        executableURL: appURL.appendingPathComponent(executablePath),
                        arguments: [workspaceURL.path]
                    )
                ),
                appName
            )
        }
    }

    private func fakeApp(named name: String, executablePaths: [String]) throws -> URL {
        let appURL = try temporaryDirectory().appendingPathComponent("\(name).app")
        for executablePath in executablePaths {
            let executableURL = appURL.appendingPathComponent(executablePath)
            try FileManager.default.createDirectory(
                at: executableURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try "#!/bin/sh\nexit 0\n".write(to: executableURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executableURL.path)
        }
        return appURL
    }
}
