import Foundation

public enum CSVExport {
    private static func cell(_ value: String) -> String {
        // Prevent spreadsheet formula execution when a user opens an exported file.
        let first = value.trimmingCharacters(in: .whitespacesAndNewlines).first
        let safe = first.map { "=+-@".contains($0) } == true ? "'" + value : value
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    private static func rows(_ values: [[String]]) -> String {
        "\u{FEFF}" + values.map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
    public static func plan(_ plan: Plan) -> String {
        rows([["Included", "Original path", "Destination path", "Rule", "Edited", "Issue"]] + plan.proposals.map {
            [$0.included ? "Yes" : "No", plan.source.url.appendingPathComponent($0.snapshot.relativePath).path,
             plan.destination.url.appendingPathComponent($0.destination).path, $0.explanation,
             $0.edited ? "Yes" : "No", $0.issue ?? ""]
        })
    }
    public static func history(_ operations: [TriageOperation]) -> String {
        let formatter = ISO8601DateFormatter()
        return rows([["TriageOperation ID", "State", "Original path", "Destination path", "Rule", "Updated", "Message", "Recovery attempts"]] + operations.map {
            [$0.id.uuidString, $0.state.rawValue, $0.source.url.appendingPathComponent($0.originalPath).path,
             $0.destination.url.appendingPathComponent($0.destinationPath).path, $0.rule,
             formatter.string(from: $0.updatedAt), $0.message ?? "", $0.recoveryAttempts.map(\.outcome).joined(separator: " | ")]
        })
    }
}
