import Foundation

struct T3LogRoots {
    private let base: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         environment: [String: String] = ProcessInfo.processInfo.environment) {
        if let path = environment["T3CODE_HOME"], path.hasPrefix("/") {
            base = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            base = home.appendingPathComponent(".t3", isDirectory: true)
        }
    }

    func antigravity(including cli: URL) -> [URL] {
        roots(including: cli, provider: "antigravity", subpath: "antigravity-acp/conversations")
    }

    func codex(including cli: URL) -> [URL] {
        roots(including: cli, provider: "codex", subpath: "shadow/sessions")
    }

    private func roots(including cli: URL, provider: String, subpath: String) -> [URL] {
        let directory = base.appendingPathComponent("userdata/providers/\(provider)", isDirectory: true)
        let profiles = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []
        // T3 can link multiple shadow homes back to the same CLI session directory.
        var seen = Set<String>()
        let candidates = [cli] + profiles.sorted { $0.path < $1.path }.map {
            $0.appendingPathComponent(subpath, isDirectory: true)
        }
        return candidates.compactMap { url in
            let root = url.resolvingSymlinksInPath().standardizedFileURL
            return seen.insert(root.path).inserted ? root : nil
        }
    }
}
