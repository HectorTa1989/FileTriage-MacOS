import AppKit
import Foundation
#if SWIFT_PACKAGE
import FileTriageCore
#endif

struct FolderGrant: Codable, Identifiable {
    let id: UUID
    var bookmark: Data
    var path: String
    var lastValidated: Date
}

final class FolderLease {
    let url: URL
    private let scoped: Bool
    init(url: URL) throws {
        let active = url.startAccessingSecurityScopedResource()
        do { try SafeFileSystem.validateLocalFolder(url) }
        catch {
            if active { url.stopAccessingSecurityScopedResource() }
            throw error
        }
        self.url = url
        scoped = active
    }
    deinit { if scoped { url.stopAccessingSecurityScopedResource() } }
}

@MainActor
final class FolderAccess {
    private(set) var grants: [FolderGrant]
    private let storeURL: URL

    init(directory: URL) throws {
        storeURL = directory.appendingPathComponent("folder-grants.json")
        if FileManager.default.fileExists(atPath: storeURL.path) {
            grants = try JSONDecoder().decode([FolderGrant].self, from: Data(contentsOf: storeURL))
        } else { grants = [] }
    }

    func remember(_ url: URL, replacing id: UUID? = nil) throws -> FolderGrant {
        let lease = try FolderLease(url: url)
        defer { withExtendedLifetime(lease) {} }
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL
        let existing = grants.first { $0.path == canonical.path }
        let grant = FolderGrant(id: id ?? existing?.id ?? UUID(),
            bookmark: try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil),
            path: canonical.path, lastValidated: Date())
        var updated = grants.filter { $0.id != grant.id }
        updated.append(grant)
        try persist(updated)
        grants = updated
        return grant
    }

    func lease(_ id: UUID) throws -> FolderLease {
        guard let index = grants.firstIndex(where: { $0.id == id }) else { throw TriageError("Folder permission is missing. Choose the folder again.") }
        var stale = false
        let url = try URL(resolvingBookmarkData: grants[index].bookmark, options: [.withSecurityScope, .withoutUI],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        let lease = try FolderLease(url: url)
        if stale {
            var updated = grants
            updated[index].bookmark = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            updated[index].lastValidated = Date()
            try persist(updated)
            grants = updated
        }
        return lease
    }

    func leases(for ids: Set<UUID>) throws -> [FolderLease] {
        try ids.map { try lease($0) }
    }

    func root(_ id: UUID) throws -> FolderRoot {
        let lease = try lease(id)
        defer { withExtendedLifetime(lease) {} }
        return try FolderRoot(grantID: id, url: lease.url)
    }

    private func persist(_ updated: [FolderGrant]) throws {
        try JSONEncoder().encode(updated).write(to: storeURL, options: .atomic)
    }
}
