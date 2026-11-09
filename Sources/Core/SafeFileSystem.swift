import Foundation
import CryptoKit
import Darwin

/// All mutations use descriptor-relative, no-follow traversal and an exclusive rename.
/// There is deliberately no copy/delete fallback, so cross-device moves fail closed.
public enum SafeFileSystem {
    private final class Descriptor {
        let raw: Int32
        init(_ raw: Int32) throws {
            guard raw >= 0 else { throw posixError() }
            self.raw = raw
        }
        deinit { close(raw) }
    }

    private static func posixError() -> TriageError {
        TriageError(String(cString: strerror(errno)))
    }

    private static func identity(_ value: stat) -> FileIdentity {
        FileIdentity(device: UInt64(UInt32(bitPattern: value.st_dev)), inode: UInt64(value.st_ino), size: value.st_size,
            modifiedSeconds: Int64(value.st_mtimespec.tv_sec), modifiedNanos: Int64(value.st_mtimespec.tv_nsec),
            birthSeconds: Int64(value.st_birthtimespec.tv_sec), birthNanos: Int64(value.st_birthtimespec.tv_nsec))
    }

    public static func identity(at url: URL, directory: Bool = false) throws -> FileIdentity {
        var value = stat()
        guard lstat(url.path, &value) == 0 else { throw posixError() }
        guard (value.st_mode & mode_t(S_IFMT)) == mode_t(directory ? S_IFDIR : S_IFREG) else {
            throw TriageError("Only ordinary local files and folders are supported; symbolic links are excluded.")
        }
        return identity(value)
    }

    public static func validateLocalFolder(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
            .volumeIsLocalKey, .volumeURLKey, .volumeSupportsExclusiveRenamingKey])
        guard values.isDirectory == true, values.isSymbolicLink != true, values.isPackage != true,
              values.volumeIsLocal == true, url.path != "/", values.volume?.standardizedFileURL != url.standardizedFileURL else {
            throw TriageError("Choose an ordinary local folder, not a volume root, package, link, or network drive.")
        }
        guard values.volumeSupportsExclusiveRenaming == true else {
            throw TriageError("This volume does not support exclusive renames. Choose a local APFS or HFS+ folder.")
        }
    }

    public static func validateRoot(_ root: FolderRoot) throws {
        try validateLocalFolder(root.url)
        let observed = try identity(at: root.url, directory: true)
        guard observed.sameObject(as: root.identity) else { throw TriageError("Folder identity changed. Select the folder and scan again.") }
    }

    private static func openRoot(_ root: FolderRoot) throws -> Descriptor {
        try validateRoot(root)
        let fd = try Descriptor(open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
        var value = stat()
        guard fstat(fd.raw, &value) == 0 else { throw posixError() }
        guard identity(value).sameObject(as: root.identity) else { throw TriageError("Folder changed while opening it.") }
        return fd
    }

    private static func directory(root: FolderRoot, parts: [String], create: Bool) throws -> Descriptor {
        var current = try openRoot(root)
        var url = root.url
        for part in parts {
            try Task.checkCancellation()
            url.appendPathComponent(part, isDirectory: true)
            // Known package suffixes are rejected even when the folder does not exist yet.
            if ["app", "bundle", "framework", "photoslibrary", "photolibrary", "pages", "numbers", "key", "rtfd", "pkg"].contains(url.pathExtension.lowercased()) {
                throw TriageError("Package contents are excluded.")
            }
            if create {
                let result = mkdirat(current.raw, part, 0o755)
                if result != 0 && errno != EEXIST { throw posixError() }
            }
            let next = try Descriptor(openat(current.raw, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
            var value = stat()
            guard fstat(next.raw, &value) == 0 else { throw posixError() }
            guard identity(value).device == root.identity.device else { throw TriageError("Mounted volumes inside a folder are excluded.") }
            let values = try url.resourceValues(forKeys: [.isPackageKey, .isAliasFileKey])
            guard values.isPackage != true, values.isAliasFile != true else { throw TriageError("Packages and aliases are excluded.") }
            current = next
        }
        return current
    }

    private static func components(_ relative: String) throws -> [String] {
        if let issue = RuleEngine.pathIssue(relative) { throw TriageError(issue) }
        return relative.split(separator: "/").map(String.init)
    }

    public static func validateDirectory(root: FolderRoot, relative: String) throws {
        _ = try directory(root: root, parts: components(relative), create: false)
    }

    private static func parent(root: FolderRoot, relative: String, create: Bool = false) throws -> (Descriptor, String) {
        let parts = try components(relative)
        return (try directory(root: root, parts: Array(parts.dropLast()), create: create), parts.last!)
    }

    private static func fileInfo(parent: Descriptor, name: String) throws -> stat {
        var value = stat()
        guard fstatat(parent.raw, name, &value, AT_SYMLINK_NOFOLLOW) == 0 else { throw posixError() }
        guard (value.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else { throw TriageError("Not an ordinary file (links and packages are excluded).") }
        guard value.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND) == 0 else {
            throw TriageError("This file is locked. Unlock it in Finder before trying again.")
        }
        guard value.st_flags & UInt32(SF_DATALESS) == 0 else {
            throw TriageError("This is a cloud placeholder. Download it explicitly in Finder, then scan again.")
        }
        guard value.st_nlink == 1 else { throw TriageError("Hard-linked files are excluded to keep recovery unambiguous.") }
        return value
    }

    public static func snapshot(root: FolderRoot, relative: String) throws -> FileIdentity {
        let (folder, name) = try parent(root: root, relative: relative)
        let url = root.url.appendingPathComponent(relative)
        let values = try url.resourceValues(forKeys: [.isPackageKey, .isAliasFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        guard values.isPackage != true, values.isAliasFile != true else { throw TriageError("Packages and aliases are excluded.") }
        guard values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus == .current else {
            throw TriageError("Download this cloud file in Finder before scanning it.")
        }
        let result = identity(try fileInfo(parent: folder, name: name))
        guard result.device == root.identity.device else { throw TriageError("Cross-volume files are excluded.") }
        return result
    }

    public static func digest(root: FolderRoot, relative: String, expected: FileIdentity) throws -> String {
        guard try snapshot(root: root, relative: relative) == expected else { throw TriageError("File changed since the scan. Scan again.") }
        let (folder, name) = try parent(root: root, relative: relative)
        let file = try Descriptor(openat(folder.raw, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC))
        var value = stat()
        guard fstat(file.raw, &value) == 0 else { throw posixError() }
        guard identity(value) == expected else { throw TriageError("File changed while opening it.") }
        guard value.st_flags & UInt32(SF_DATALESS) == 0 else { throw TriageError("File became a cloud placeholder.") }
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 1_048_576)
        while true {
            try Task.checkCancellation()
            let count = buffer.withUnsafeMutableBytes { Darwin.read(file.raw, $0.baseAddress!, $0.count) }
            if count < 0 { if errno == EINTR { continue }; throw posixError() }
            if count == 0 { break }
            hasher.update(data: Data(buffer.prefix(count)))
        }
        guard fstat(file.raw, &value) == 0 else { throw posixError() }
        guard identity(value) == expected, try snapshot(root: root, relative: relative) == expected else {
            throw TriageError("File changed while reading it. No move was attempted.")
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Throws on any occupant, including a dangling symlink. Missing parents are fine at preview time.
    public static func requireAbsent(root: FolderRoot, relative: String) throws {
        _ = try components(relative)
        try validateRoot(root)
        var url = root.url
        let parts = try components(relative)
        for (index, part) in parts.enumerated() {
            url.appendPathComponent(part)
            var value = stat()
            if lstat(url.path, &value) != 0 {
                if errno == ENOENT { return }
                throw posixError()
            }
            if index == parts.count - 1 { throw TriageError("Destination already exists. Edit the name or exclude this file.") }
            guard (value.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else { throw TriageError("A destination parent is a link or is not a folder.") }
            try validateDirectory(root: root, relative: parts.prefix(index + 1).joined(separator: "/"))
        }
    }

    public static func move(from source: FolderRoot, path: String, to destination: FolderRoot,
                            newPath: String, expected: FileIdentity) throws {
        guard source.identity.device == destination.identity.device else { throw TriageError("Choose folders on the same local volume.") }
        guard try snapshot(root: source, relative: path) == expected else { throw TriageError("Source changed. Scan again.") }
        try requireAbsent(root: destination, relative: newPath)
        let (from, oldName) = try parent(root: source, relative: path)
        let (to, newName) = try parent(root: destination, relative: newPath, create: true)
        guard identity(try fileInfo(parent: from, name: oldName)) == expected else { throw TriageError("Source changed before moving.") }
        // Atomic no-clobber operation. A concurrent destination creation returns EEXIST.
        let result = oldName.withCString { oldPointer in
            newName.withCString { newPointer in
                renameatx_np(from.raw, oldPointer, to.raw, newPointer, UInt32(RENAME_EXCL))
            }
        }
        guard result == 0 else { throw posixError() }
        // Best effort directory durability; journal reconciliation handles interrupted outcomes.
        _ = fsync(from.raw)
        _ = fsync(to.raw)
    }
}
