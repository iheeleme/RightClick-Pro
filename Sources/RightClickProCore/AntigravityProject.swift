import Foundation

// Antigravity Desktop 2.x routes links by project ID, not by filesystem path.
// Decode only the local folder mapping. Never create projects or grant access here.
struct AntigravityProject: Decodable {
    struct Resources: Decodable {
        var resources: [Resource]?
    }

    struct Resource: Decodable {
        struct GitFolder: Decodable {
            var folderUri: String?
        }

        var folderUri: String?
        var gitFolder: GitFolder?
    }

    let id: String
    let projectResources: Resources

    static func projectID(for workspace: URL, in directory: URL, fileManager: FileManager) -> String? {
        guard let files = try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: .skipsHiddenFiles
        ) else { return nil }

        let target = workspace.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        var best: (depth: Int, id: String)?
        for file in files.sorted(by: { $0.path < $1.path }) where file.pathExtension == "json" {
            guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  info.isRegularFile == true, info.isSymbolicLink != true,
                  let data = try? Data(contentsOf: file),
                  let project = try? JSONDecoder().decode(Self.self, from: data),
                  !project.id.isEmpty else { continue }

            for resource in project.projectResources.resources ?? [] {
                guard let uri = resource.gitFolder?.folderUri ?? resource.folderUri,
                      let url = URL(string: uri), url.isFileURL,
                      url.host == nil || url.host == "" || url.host == "localhost" else { continue }
                let root = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
                if target.starts(with: root), root.count > (best?.depth ?? 0) {
                    best = (root.count, project.id)
                }
            }
        }
        return best?.id
    }
}
