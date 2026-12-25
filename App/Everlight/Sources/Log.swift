import Foundation
import os

/// A value that is safe to write to logs and diagnostic exports.
///
/// Logging only accepts `SafeValue`s and static event names, so a log line can
/// never contain journal text, drawings, drafts or anything the player typed
/// (plan §5.2). Text values go through `SafeValue.id`, which keeps only
/// identifier characters and caps the length. It is meant for version numbers,
/// identifiers and time zone names, never for player content.
enum SafeValue: Equatable, Sendable, CustomStringConvertible {
    case int(Int)
    case bool(Bool)
    case double(Double)
    case id(String)
    case unknown

    /// Characters an identifier may contain. Everything else is replaced with "_".
    static let allowedIdentifierCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-/+:"
    )

    /// Longest identifier kept, in characters. Longer values are cut.
    static let maximumIdentifierLength = 64

    /// Makes an identifier value, keeping only allowed characters.
    static func identifier(_ raw: String) -> SafeValue {
        let cleaned = String(raw.unicodeScalars.map { scalar in
            allowedIdentifierCharacters.contains(scalar) ? Character(scalar) : "_"
        })
        return .id(String(cleaned.prefix(maximumIdentifierLength)))
    }

    var description: String {
        switch self {
        case .int(let value): return String(value)
        case .bool(let value): return value ? "true" : "false"
        case .double(let value): return String(format: "%.3f", value)
        case .id(let value): return value
        case .unknown: return "unknown"
        }
    }
}

/// The app's single logging entry point (plan §5.1).
enum Log {
    static let subsystem = "com.krowsingre.everlight"

    enum Category: String, CaseIterable, Sendable {
        case startup, calendar, content, journal, sync, rewind, endings, ui
    }

    enum Level: Sendable {
        case debug, info, error
    }

    private static let loggers: [Category: Logger] = Dictionary(
        uniqueKeysWithValues: Category.allCases.map { ($0, Logger(subsystem: subsystem, category: $0.rawValue)) }
    )

    /// Formats an event and its fields as one line. Used by `write` and by tests.
    static func format(_ event: StaticString, _ fields: [(String, SafeValue)]) -> String {
        guard !fields.isEmpty else { return "\(event)" }
        let rendered = fields.map { "\($0.0)=\($0.1)" }.joined(separator: " ")
        return "\(event) \(rendered)"
    }

    /// Writes one log line. The event name is static and the fields are safe
    /// values, so the whole line can be marked public.
    static func write(
        _ level: Level,
        _ category: Category,
        _ event: StaticString,
        _ fields: [(String, SafeValue)] = []
    ) {
        let line = format(event, fields)
        let logger = loggers[category] ?? Logger(subsystem: subsystem, category: category.rawValue)
        switch level {
        case .debug: logger.debug("\(line, privacy: .public)")
        case .info: logger.info("\(line, privacy: .public)")
        case .error: logger.error("\(line, privacy: .public)")
        }
    }

    static func info(_ category: Category, _ event: StaticString, _ fields: [(String, SafeValue)] = []) {
        write(.info, category, event, fields)
    }

    static func error(_ category: Category, _ event: StaticString, _ fields: [(String, SafeValue)] = []) {
        write(.error, category, event, fields)
    }
}
