import Foundation

public struct FileIdentity: Codable, Hashable, Sendable {
    public let device: UInt64
    public let inode: UInt64
    public let size: Int64
    public let modifiedSeconds: Int64
    public let modifiedNanos: Int64
    public let birthSeconds: Int64
    public let birthNanos: Int64

    public func sameObject(as other: Self) -> Bool {
        device == other.device && inode == other.inode && birthSeconds == other.birthSeconds && birthNanos == other.birthNanos
    }
}

public struct FolderRoot: Codable, Hashable, Sendable {
    public let grantID: UUID
    public let path: String
    public let identity: FileIdentity
    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }

    public init(grantID: UUID, url: URL) throws {
        try SafeFileSystem.validateLocalFolder(url)
        let clean = url.resolvingSymlinksInPath().standardizedFileURL
        self.grantID = grantID
        self.path = clean.path
        self.identity = try SafeFileSystem.identity(at: clean, directory: true)
    }
}

public struct FileSnapshot: Identifiable, Codable, Sendable {
    public let id: UUID
    public let relativePath: String
    public let identity: FileIdentity
    public let modifiedAt: Date
    public var name: String { (relativePath as NSString).lastPathComponent }
    public var fileExtension: String { (name as NSString).pathExtension.lowercased() }

    public init(relativePath: String, identity: FileIdentity, modifiedAt: Date) {
        self.id = UUID()
        self.relativePath = relativePath
        self.identity = identity
        self.modifiedAt = modifiedAt
    }
}

public struct ScanReport: Sendable {
    public var files: [FileSnapshot] = []
    public var skipped: Int = 0
    public var issues: [String] = []
    public init() {}
}

public enum Template: String, CaseIterable, Identifiable, Codable, Sendable {
    case documents, screenshots, projects
    public var id: Self { self }
    public var title: String {
        switch self {
        case .documents: return "Documents by type"
        case .screenshots: return "Screenshots by month"
        case .projects: return "Project keywords"
        }
    }
    public var symbol: String {
        switch self {
        case .documents: return "doc.on.doc"
        case .screenshots: return "photo.on.rectangle"
        case .projects: return "folder.badge.gearshape"
        }
    }
    public var subtitle: String {
        switch self {
        case .documents: return "PDFs, text, spreadsheets & more"
        case .screenshots: return "Group screenshot names by month"
        case .projects: return "Match words in your file names"
        }
    }
}

public struct Proposal: Identifiable, Codable, Sendable {
    public let id: UUID
    public let snapshot: FileSnapshot
    public var destination: String
    public var explanation: String
    public var included: Bool
    public var issue: String?
    public var edited: Bool = false
    public init(snapshot: FileSnapshot, destination: String, explanation: String) {
        self.id = UUID()
        self.snapshot = snapshot
        self.destination = destination
        self.explanation = explanation
        self.included = true
    }
}

public struct Plan: Identifiable, Codable, Sendable {
    public let id: UUID
    public let source: FolderRoot
    public let destination: FolderRoot
    public let template: Template
    public let ruleVersion: Int
    public let createdAt: Date
    public var proposals: [Proposal]
    public init(source: FolderRoot, destination: FolderRoot, template: Template, proposals: [Proposal]) {
        self.id = UUID()
        self.source = source
        self.destination = destination
        self.template = template
        self.ruleVersion = 1
        self.createdAt = Date()
        self.proposals = proposals
    }
}

public enum OperationState: String, Codable, CaseIterable, Sendable {
    case intent, moved, failed, undoIntent, undone, needsReview
    public var title: String {
        switch self {
        case .intent: return "Move interrupted"
        case .moved: return "Organized"
        case .failed: return "Not moved"
        case .undoIntent: return "Undo interrupted"
        case .undone: return "Recovered"
        case .needsReview: return "Needs review"
        }
    }
}

public struct RecoveryAttempt: Codable, Sendable {
    public let date: Date
    public let outcome: String
}

public struct TriageOperation: Identifiable, Codable, Sendable {
    public let id: UUID
    public let planID: UUID
    public let source: FolderRoot
    public let destination: FolderRoot
    public let originalPath: String
    public let destinationPath: String
    public let identity: FileIdentity
    public let digest: String?
    public let rule: String
    public let createdAt: Date
    public var updatedAt: Date
    public var state: OperationState
    public var message: String?
    public var recoveryAttempts: [RecoveryAttempt]
    public var pendingRecovery: Bool = false

    public init(plan: Plan, proposal: Proposal, digest: String?, state: OperationState = .intent, message: String? = nil) {
        id = UUID(); planID = plan.id
        source = plan.source; destination = plan.destination
        originalPath = proposal.snapshot.relativePath; destinationPath = proposal.destination
        identity = proposal.snapshot.identity; self.digest = digest
        rule = proposal.explanation + (proposal.edited ? " • Destination edited by you" : "")
        createdAt = Date(); updatedAt = createdAt
        self.state = state; self.message = message; recoveryAttempts = []
    }
}

public struct TriageError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
