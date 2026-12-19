import Foundation
import PortfoxKit

struct Checkout {
    let directory: URL
    let gitRoot: URL?
    let projectRoot: URL?

    init(_ path: String) throws {
        let directory = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw CLIError.usage("--cwd must be an existing directory.")
        }
        self.directory = directory
        gitRoot = Self.gitRoot(of: directory)
        projectRoot = ProjectResolver().resolve(serviceDirectory: directory)?.root
            .resolvingSymlinksInPath().standardizedFileURL
    }

    func contains(_ service: RunningService) -> Bool {
        guard service.hasHostProcess else { return false }
        let location = service.listenerProcess.workingDirectoryURL ?? service.project?.serviceDirectory
        guard let location else { return false }
        let canonical = location.resolvingSymlinksInPath().standardizedFileURL
        let actualGitRoot = Self.gitRoot(of: canonical)
        if let gitRoot {
            return actualGitRoot == gitRoot
        }
        guard actualGitRoot == nil else { return false }
        let anchor = projectRoot ?? directory
        return canonical.pathComponents.starts(with: anchor.pathComponents)
    }

    private static func gitRoot(of directory: URL) -> URL? {
        var current = directory
        while true {
            if FileManager.default.fileExists(atPath: current.appendingPathComponent(".git").path) {
                return current
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { return nil }
            current = parent
        }
    }
}
