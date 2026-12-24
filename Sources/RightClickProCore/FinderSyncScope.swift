import Foundation

public enum FinderSyncScope {
    public static var globalRoot: URL {
        URL(fileURLWithPath: "/")
    }

    public static func syncRoots(mountedVolumes: [URL] = []) -> [URL] {
        var roots = [globalRoot]
        var paths: Set<String> = ["/"]
        for volume in mountedVolumes where volume.isFileURL {
            let root = volume.standardizedFileURL
            if paths.insert(root.path).inserted {
                roots.append(root)
            }
        }
        return roots
    }

    public static func contextIsInGlobalScope(_ context: FinderContext) -> Bool {
        true
    }
}
