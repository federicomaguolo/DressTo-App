import Foundation
import os

/// Lightweight launch diagnostics: each step is appended to Documents/diagnostics.log (readable from
/// the device container in Xcode or `devicectl`) and mirrored to the unified log.
nonisolated enum Diagnostics {
    private static let logger = Logger(subsystem: "Wardrobe", category: "load")
    private static let queue = DispatchQueue(label: "wardrobe.diagnostics")
    private static let start = Date()

    private static let fileURL: URL? = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask).first?
        .appendingPathComponent("diagnostics.log")

    /// Starts a fresh log for this launch.
    static func beginSession() {
        queue.sync {
            guard let fileURL else { return }
            try? Data().write(to: fileURL)
        }
        log("launch")
    }

    static func log(_ message: String) {
        let elapsed = String(format: "%7.3f", Date().timeIntervalSince(start))
        let line = "\(elapsed)s  \(message)\n"
        logger.log("\(line, privacy: .public)")
        queue.async {
            guard let fileURL, let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: fileURL)
            }
        }
    }
}
