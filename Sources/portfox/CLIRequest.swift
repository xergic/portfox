import Foundation

struct CLIError: Error, Equatable {
    let code: String
    let message: String

    static func usage(_ message: String) -> Self {
        Self(code: "usage", message: message)
    }

    static func refused(_ message: String) -> Self {
        Self(code: "refused", message: message)
    }
}

enum CLIRequest: Equatable {
    case help
    case list
    case find(path: String)
    case inspect(port: Int)
    case duplicates
    case leftovers
    case stop(port: Int, expectedIdentity: String?)

    init(arguments: [String]) throws {
        if arguments.contains("--help") || arguments.contains("-h") || arguments == ["help"] {
            self = .help
            return
        }

        let args = arguments.filter { $0 != "--json" }
        switch args {
        case [], ["list"]: self = .list
        case ["find"]: self = .find(path: FileManager.default.currentDirectoryPath)
        case ["duplicates"]: self = .duplicates
        case ["leftovers"]: self = .leftovers
        default:
            switch (args.first, args.count) {
            case ("find", 3) where args[1] == "--cwd":
                self = .find(path: args[2])
            case ("inspect", 2):
                self = try .inspect(port: Self.port(args[1]))
            case ("stop", 3) where args[2] == "--confirm":
                self = try .stop(port: Self.port(args[1]), expectedIdentity: nil)
            case ("stop", 5) where args[2] == "--confirm" && args[3] == "--expect-identity":
                self = try .stop(port: Self.port(args[1]), expectedIdentity: args[4])
            case ("stop", 2):
                throw CLIError.usage("Stopping requires --confirm. Inspect the port first.")
            default:
                throw CLIError.usage("Invalid command or arguments. Run portfox --help.")
            }
        }
    }

    private static func port(_ argument: String) throws -> Int {
        guard let port = Int(argument), (1...65535).contains(port) else {
            throw CLIError.usage("Provide a TCP port from 1 to 65535.")
        }
        return port
    }
}
