import Foundation

public enum ResourceLocator {
    public static func songsURL() -> URL? {
        findFile(name: "songs", ext: "json", sharedRelativePath: "shared/data/songs.json")
    }

    public static func audioDirectoryURL() -> URL? {
        let root = findSharedRoot()
        let candidate = root?.appendingPathComponent("shared/audio/piano")
        if let candidate, directoryExists(candidate) {
            return candidate
        }
        if let direct = Bundle.main.url(forResource: "piano", withExtension: nil),
           directoryExists(direct) {
            return direct
        }
        if let env = ProcessInfo.processInfo.environment["NOCTURNE_AUDIO_DIR"] {
            let url = URL(fileURLWithPath: env, isDirectory: true)
            if directoryExists(url) { return url }
        }
        return nil
    }

    public static func findSharedRoot() -> URL? {
        if let env = ProcessInfo.processInfo.environment["NOCTURNE_PROJECT_ROOT"] {
            let url = URL(fileURLWithPath: env, isDirectory: true)
            if directoryExists(url.appendingPathComponent("shared")) { return url }
        }
        if let resourceRoot = Bundle.main.resourceURL,
           directoryExists(resourceRoot.appendingPathComponent("piano")),
           FileManager.default.fileExists(atPath: resourceRoot.appendingPathComponent("songs.json").path) {
            return resourceRoot
        }

        var candidates: [URL] = []
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true))
        candidates.append(URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent())

        for seed in candidates {
            var cursor = seed.standardizedFileURL
            for _ in 0..<10 {
                if FileManager.default.fileExists(atPath: cursor.appendingPathComponent("shared/data/songs.json").path) {
                    return cursor
                }
                let parent = cursor.deletingLastPathComponent()
                if parent.path == cursor.path { break }
                cursor = parent
            }
        }
        return nil
    }

    private static func findFile(name: String, ext: String, sharedRelativePath: String) -> URL? {
        if let bundled = Bundle.main.url(forResource: name, withExtension: ext) {
            return bundled
        }
        if let root = findSharedRoot() {
            let candidate = root.appendingPathComponent(sharedRelativePath)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    private static func directoryExists(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }
}

public enum SongLibrary {
    public static func bundled() throws -> [Song] {
        guard let url = ResourceLocator.songsURL() else {
            throw NSError(
                domain: "Nocturne.SongLibrary",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "找不到示范曲库数据 songs.json"]
            )
        }
        return try load(from: url)
    }

    public static func load(from url: URL) throws -> [Song] {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([Song].self, from: data)
    }
}
