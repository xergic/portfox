import AppKit

// Run after make app. Exercise the real popup with and without its transient
// memory count. The rightmost glyph in the first header row is Refresh.
let app = URL(fileURLWithPath: "build/Build/Products/Debug/Portfox.app/Contents/MacOS/Portfox")
func refreshEdge(extra: [String]) throws -> Int {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: file) }
    let task = Process()
    task.executableURL = app
    task.arguments = ["--snapshot", file.path, "--demo", "-hidesDaemons", "NO"] + extra
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0, let image = NSBitmapImageRep(data: try Data(contentsOf: file)) else {
        fatalError("Could not render the popup")
    }
    // SnapshotRenderer uses 2x. Compare against the surface in either theme.
    let background = image.colorAt(x: 0, y: 0)!.usingColorSpace(.deviceRGB)!.redComponent
    for x in (0..<image.pixelsWide).reversed() {
        for y in 24..<80 {
            let red = image.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!.redComponent
            if abs(red - background) > 0.2 { return x }
        }
    }
    fatalError("Missing refresh icon")
}

let idle = try refreshEdge(extra: [])
let freed = try refreshEdge(extra: ["--freed"])
print("Refresh right edge in pixels: \(idle) → \(freed)")
if idle != freed { exit(1) }
