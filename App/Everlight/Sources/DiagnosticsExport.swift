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

    /// Reads this process's recent log lines from the app's own subsystem.
    static func recentLogLines(now: Date = Date()) -> [String] {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let position = store.position(date: now.addingTimeInterval(-logWindow))
            return try store.getEntries(at: position)
                .compactMap { $0 as? OSLogEntryLog }
                .filter { $0.subsystem == Log.subsystem }
                .map { "\(iso8601($0.date)) [\($0.category)] \($0.composedMessage)" }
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
