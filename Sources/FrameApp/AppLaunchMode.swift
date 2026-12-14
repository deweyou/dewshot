import Foundation

struct AppLaunchMode {
    static let current = Self(bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments)

    let isDevelopment: Bool
    let usesGlobalShortcuts: Bool

    init(bundleID: String?, arguments: [String]) {
        isDevelopment = bundleID == "dev.deweyou.dewshot.dev"
        usesGlobalShortcuts = !isDevelopment || arguments.contains("--hotkeys")
    }
}
