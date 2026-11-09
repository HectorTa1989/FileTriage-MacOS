import Foundation

public actor Scanner {
    public init() {}

    public func scan(root: FolderRoot, excluding destination: FolderRoot?, limit: Int = 100_000,
                     progress: @Sendable (Int) async -> Void = { _ in }) async throws -> ScanReport {
        try SafeFileSystem.validateRoot(root)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
            .isAliasFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .fileSizeKey, .contentModificationDateKey]
        var report = ScanReport()
        // Explicit directory stack: avoids traversing symlink/package children and allows bounded cancellation.
        var folders = [root.url]
        let excludedPath = destination.flatMap { $0.path == root.path ? nil : $0.path }
        var visited = 0
        while let folder = folders.popLast() {
            try Task.checkCancellation()
            if folder != root.url {
                let relative = String(folder.path.dropFirst(root.path.count + 1))
                try SafeFileSystem.validateDirectory(root: root, relative: relative)
            }
            let children: [URL]
            do {
                children = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
            } catch {
                report.issues.append("Cannot read \(folder.lastPathComponent): \(error.localizedDescription)")
                continue
            }
            for url in children {
                try Task.checkCancellation()
                visited += 1
                guard visited <= limit else { throw TriageError("Scan limit of \(limit) entries reached. Select a smaller folder.") }
                if visited.isMultiple(of: 100) { await progress(visited) }
                do {
                    let values = try url.resourceValues(forKeys: keys)
                    if values.isSymbolicLink == true || values.isAliasFile == true || values.isPackage == true || url.path == excludedPath {
                        report.skipped += 1; continue
                    }
                    if values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus != .current {
                        report.skipped += 1; continue
                    }
                    if values.isDirectory == true { folders.append(url); continue }
                    guard values.isRegularFile == true else { report.skipped += 1; continue }
                    let relative = String(url.path.dropFirst(root.path.count + 1))
                    guard RuleEngine.pathIssue(relative) == nil else { report.skipped += 1; continue }
                    let identity = try SafeFileSystem.snapshot(root: root, relative: relative)
                    report.files.append(FileSnapshot(relativePath: relative, identity: identity,
                        modifiedAt: Date(timeIntervalSince1970: Double(identity.modifiedSeconds))))
                } catch {
                    report.skipped += 1
                    if report.issues.count < 100 { report.issues.append("\(url.lastPathComponent): \(error.localizedDescription)") }
                }
            }
        }
        report.files.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        await progress(visited)
        return report
    }
}
