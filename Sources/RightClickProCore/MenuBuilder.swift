import Foundation

public enum MenuIconDescriptor: Equatable, Sendable {
    case systemSymbol(String)
    case appBundleIdentifier(String)
    case filePath(String)
    case fileExtension(String)
    case folder
}

public extension MenuIconDescriptor {
    var requiresExternalResourceLookup: Bool {
        switch self {
        case .appBundleIdentifier, .filePath:
            return true
        case .systemSymbol, .fileExtension, .folder:
            return false
        }
    }

    var lightweightFallback: MenuIconDescriptor {
        switch self {
        case .appBundleIdentifier:
            return .systemSymbol("app")
        case .filePath(let path):
            let fileExtension = URL(fileURLWithPath: path).pathExtension
            return fileExtension.isEmpty ? .folder : .fileExtension(fileExtension)
        case .systemSymbol, .fileExtension, .folder:
            return self
        }
    }
}

public enum MenuIconResolver {
    public static func icon(
        for action: RightClickProAction,
        config: RightClickProConfig,
        bookmarks: DirectoryBookmarkCatalog = DirectoryBookmarkCatalog()
    ) -> MenuIconDescriptor {
        switch action.kind {
        case .openDirectory, .moveToDirectory, .copyToDirectory:
            if
                let directoryID = action.payload.directoryID,
                let bookmark = bookmarks.bookmark(id: directoryID)
            {
                return .filePath(bookmark.path)
            }
            return .folder
        case .copyPath:
            return .systemSymbol("doc.on.doc")
        case .cut:
            return .systemSymbol("scissors")
        case .paste:
            return .systemSymbol("doc.on.clipboard")
        case .createFile:
            if
                let templateID = action.payload.templateID,
                let template = config.fileTemplates.first(where: { $0.id == templateID })
            {
                let fileExtension = URL(fileURLWithPath: template.defaultFileName).pathExtension
                return fileExtension.isEmpty ? .systemSymbol("doc") : .fileExtension(fileExtension)
            }
            return .systemSymbol("doc.badge.plus")
        case .openInApp:
            if
                let entrypointID = action.payload.developerEntrypointID,
                let entrypoint = config.developerEntrypoints.first(where: { $0.id == entrypointID })
            {
                return .appBundleIdentifier(entrypoint.bundleIdentifier)
            }
            return .systemSymbol("app")
        case .runCommand:
            if let id = action.payload.commandTemplateID,
               let bundleID = config.commandTemplates.first(where: { $0.id == id })?.iconBundleIdentifier,
               !bundleID.isEmpty {
                return .appBundleIdentifier(bundleID)
            }
            return .systemSymbol("terminal")
        case .undoOperation:
            return .systemSymbol("arrow.uturn.backward")
        }
    }
}

public struct MenuItemPresentation: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var actionID: String
    public var group: MenuGroup?
    public var order: Int
    public var icon: MenuIconDescriptor?

    public init(
        id: String,
        title: String,
        actionID: String,
        group: MenuGroup?,
        order: Int,
        icon: MenuIconDescriptor? = nil
    ) {
        self.id = id
        self.title = title
        self.actionID = actionID
        self.group = group
        self.order = order
        self.icon = icon
    }
}

public struct MenuPresentation: Equatable, Sendable {
    public var rootItems: [MenuItemPresentation]
    public var customSubmenuItems: [String: [MenuItemPresentation]] = [:]
    public var customSubmenuNames: [String] {
        customSubmenuItems.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    public var groupedSubmenuItems: [MenuGroup: [MenuItemPresentation]]

    public init(
        rootItems: [MenuItemPresentation] = [],
        groupedSubmenuItems: [MenuGroup: [MenuItemPresentation]] = [:]
    ) {
        self.rootItems = rootItems
        self.groupedSubmenuItems = groupedSubmenuItems
    }
}

public struct MenuBuilder {
    public init() {}

    public func buildMenu(
        config: RightClickProConfig,
        context: FinderContext,
        bookmarks: DirectoryBookmarkCatalog = DirectoryBookmarkCatalog(),
        hasCutItems: Bool = true
    ) -> MenuPresentation {
        let visibleActions = config.actions
            .filter { $0.isEnabled }
            .filter { $0.visibility.contains(context.invocation.visibility) }
            .filter { $0.kind != .paste || (hasCutItems && context.pasteDestination != nil) }
            .sorted { lhs, rhs in
                if lhs.order == rhs.order {
                    return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                }
                return lhs.order < rhs.order
            }

        let rootItems = visibleActions
            .filter { $0.placement == .rootMenu }
            .prefix(max(0, config.maxRootMenuActions))
            .map { makePresentation($0, config: config, bookmarks: bookmarks) }

        var custom: [String: [MenuItemPresentation]] = [:]
        var grouped: [MenuGroup: [MenuItemPresentation]] = [:]
        visibleActions
            .filter { $0.placement == .submenu }
            .forEach { action in
                let item = makePresentation(action, config: config, bookmarks: bookmarks)
                if let name = action.customSubmenu, !name.isEmpty {
                    custom[name, default: []].append(item)
                } else {
                    grouped[action.group ?? .fileOperations, default: []].append(item)
                }
            }

        for group in Array(grouped.keys) {
            grouped[group]?.sort(by: menuItemSort)
        }

        var presentation = MenuPresentation(rootItems: Array(rootItems), groupedSubmenuItems: grouped)
        presentation.customSubmenuItems = custom
        return presentation
    }

    private func makePresentation(
        _ action: RightClickProAction,
        config: RightClickProConfig,
        bookmarks: DirectoryBookmarkCatalog
    ) -> MenuItemPresentation {
        MenuItemPresentation(
            id: action.id,
            title: action.title,
            actionID: action.id,
            group: action.group,
            order: action.order,
            icon: MenuIconResolver.icon(for: action, config: config, bookmarks: bookmarks)
        )
    }

    private func menuItemSort(_ lhs: MenuItemPresentation, _ rhs: MenuItemPresentation) -> Bool {
        if lhs.order == rhs.order {
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        return lhs.order < rhs.order
    }
}
