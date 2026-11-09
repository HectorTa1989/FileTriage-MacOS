import Foundation

public enum RuleEngine {
    /// Planning uses snapshots only: no filesystem writes, network calls, or content inference.
    public static func makePlan(files: [FileSnapshot], source: FolderRoot, destination: FolderRoot,
                                template: Template, keywords: [String] = []) -> Plan {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        dateFormatter.dateFormat = "yyyy-MM"
        let proposals = files.compactMap { file -> Proposal? in
            let folder: String
            let reason: String
            switch template {
            case .screenshots:
                let name = file.name.lowercased()
                guard ["png", "jpg", "jpeg", "heic", "tiff"].contains(file.fileExtension),
                      name.contains("screenshot") || name.contains("screen shot") else { return nil }
                let month = dateFormatter.string(from: file.modifiedAt)
                folder = "Screenshots/\(month)"
                reason = "Screenshot name + image extension → modification month \(month) (UTC)."
            case .documents:
                let groups: [String: String] = [
                    "pdf": "PDFs", "txt": "Text", "md": "Text", "rtf": "Text",
                    "doc": "Word", "docx": "Word", "pages": "Pages",
                    "csv": "Spreadsheets", "tsv": "Spreadsheets", "xlsx": "Spreadsheets", "xls": "Spreadsheets",
                    "ppt": "Presentations", "pptx": "Presentations", "key": "Presentations"
                ]
                guard let group = groups[file.fileExtension] else { return nil }
                folder = "Documents/\(group)"
                reason = ".\(file.fileExtension) extension → Documents / \(group)."
            case .projects:
                guard let keyword = keywords.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
                    .first(where: { !$0.isEmpty && file.name.localizedCaseInsensitiveContains($0) }) else { return nil }
                // Keep user words intact; invalid path components are flagged for review.
                folder = "Projects/\(keyword)"
                reason = "File name contains “\(keyword)” (case insensitive; first matching keyword)."
            }
            return Proposal(snapshot: file, destination: "\(folder)/\(file.name)", explanation: reason)
        }
        var plan = Plan(source: source, destination: destination, template: template, proposals: proposals)
        validate(&plan)
        return plan
    }

    public static func validate(_ plan: inout Plan) {
        let counts = Dictionary(grouping: plan.proposals.filter(\.included), by: { collisionKey($0.destination) })
        for index in plan.proposals.indices {
            let row = plan.proposals[index]
            var issue = pathIssue(row.destination)
            if issue == nil && row.included && (counts[collisionKey(row.destination)]?.count ?? 0) > 1 {
                issue = "Two included files have the same destination. Edit a name or exclude a row."
            }
            if plan.source.path == plan.destination.path && collisionKey(row.snapshot.relativePath) == collisionKey(row.destination) {
                issue = "Already at this location (case-only renames are not supported)."
            }
            plan.proposals[index].issue = issue
        }
    }

    public static func pathIssue(_ path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        if path.isEmpty || path.hasPrefix("/") || parts.contains(where: {
            $0.isEmpty || $0 == "." || $0 == ".." || $0.hasPrefix(".") || $0.contains(":") ||
            $0.contains("\\") || $0.utf8.count > 255 || $0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        }) { return "Use a relative folder/name with no hidden, empty, or parent-path components."
        }
        return nil
    }

    private static func collisionKey(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.lowercased()
    }
}
