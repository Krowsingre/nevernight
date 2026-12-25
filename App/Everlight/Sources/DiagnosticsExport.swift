import Foundation
import OSLog

/// Builds the diagnostic report the player can preview and share (plan §5.4).
///
/// It contains only allowlisted report fields and this app's own log lines.
/// Every log line is written by `Log`, which accepts only static event names and
/// safe values, so no line can contain player content.
enum DiagnosticsExport {
    /// How far back to include log lines.
    static let logWindow: TimeInterval = 60 * 60

    static func makeText(report: DiagnosticsReport, logLines: [String], generatedAt: Date) -> String {
        let allowed = Set(DiagnosticsReport.allowedKeys)
        var lines = ["Everlight diagnostic report", "generated_at=\(iso8601(generatedAt))", ""]
        lines.append("[startup diagnostics]")
        for entry in report.entries where allowed.contains(entry.key) {
            lines.append("\(entry.key)=\(entry.value)")
        }
        lines.append("")
        lines.append("[recent log, last \(Int(logWindow / 60)) minutes]")
        lines.append(contentsOf: logLines.isEmpty ? ["(no log lines available)"] : logLines)
        return lines.joined(separator: "\n")
    }

    static let maxLines = 2_000

    /// Reads up to `timeout` seconds; a slow log store never blocks the preview.
    static func recentLogLines(timeout: TimeInterval) async -> [String] {
        await withCheckedContinuation { continuation in
            let once = OnceFlag()
            Task.detached(priority: .userInitiated) {
                let lines = recentLogLines()
                if once.claim() { continuation.resume(returning: lines) }
            }
            Task.detached {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if once.claim() {
                    continuation.resume(returning: ["(the device log took too long to read and was left out)"])
                }
            }
        }
    }

    /// Reads this process's recent log lines from the app's own subsystem.
    static func recentLogLines(now: Date = Date()) -> [String] {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let position = store.position(date: now.addingTimeInterval(-logWindow))
            // Filtering in the query keeps the read fast; the line cap bounds it.
            let entries = try store.getEntries(at: position,
                                               matching: NSPredicate(format: "subsystem == %@", Log.subsystem))
            var lines: [String] = []
            for case let entry as OSLogEntryLog in entries {
                lines.append("\(iso8601(entry.date)) [\(entry.category)] \(entry.composedMessage)")
                if lines.count >= maxLines { break }
            }
            return lines
        } catch {
            let nsError = error as NSError
            Log.error(.startup, "log_store_read_failed", [
                ("domain", .identifier(nsError.domain)), ("code", .int(nsError.code))
            ])
            return []
        }
    }

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

/// Lets exactly one of several racing tasks finish a continuation.
private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
