import os

/// Startup diagnostics. Deliberately tiny and deliberately permanent: everything that can stop this app
/// working (the Accessibility grant, the hotkey registration, the event tap) fails *silently* and leaves
/// an app that looks fine and does nothing. Without a record of which one failed, the only way to tell them
/// apart is guesswork.
///
/// These fire a handful of times at launch and never again, so the cost is nil.
///
///     log show --predicate 'subsystem == "com.alexvestea.QuietJump"' --last 5m --info
enum Log {
    private static let logger = Logger(subsystem: "com.alexvestea.QuietJump", category: "startup")

    static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }

    static func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
    }
}
