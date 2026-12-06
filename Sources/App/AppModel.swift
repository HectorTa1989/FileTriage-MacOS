import AppKit
import SwiftUI
import UniformTypeIdentifiers
#if SWIFT_PACKAGE
import FileTriageCore
#endif

enum WorkspacePage: String, CaseIterable { case review = "Review", history = "History" }

struct RecoveryPreview: Identifiable {
    let operation: TriageOperation
    let issue: String?
    var id: UUID { operation.id }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var page: WorkspacePage = .review
    @Published var source: FolderRoot?
    @Published var destination: FolderRoot?
    @Published var template: Template = .documents
    @Published var keywords = "Acme, Research, Website"
    @Published var plan: Plan?
    @Published var report: ScanReport?
    @Published var history: [TriageOperation] = []
    @Published var selection = Set<UUID>()
    @Published var historySelection = Set<UUID>()
    @Published var search = ""
    @Published var historyState: OperationState?
    @Published var busy = false
    @Published var status = "Choose a folder to get started"
    @Published var progress = 0.0
    @Published var errorMessage: String?
    @Published var startupIssue: String?
    @Published var accessMessage: String?
    @Published var showApply = false
    @Published var showRecovery = false
    @Published var showPro = false
    @Published var recoveryPreview: [RecoveryPreview] = []
    @Published var quickLookURL: URL?
    private var previewLease: FolderLease?
    private var access: FolderAccess?
    private var engine: OperationEngine?
    private let scanner = Scanner()
    private var task: Task<Void, Never>?
    private let dataDirectory: URL
    let pro = ProStore()

    init() {
        dataDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FileTriage", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
            access = try FolderAccess(directory: dataDirectory)
            engine = try OperationEngine(journalURL: dataDirectory.appendingPathComponent("operations.sqlite"))
            for (key, isSource) in [("sourceGrant", true), ("destinationGrant", false)] {
                if let text = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: text) {
                    do {
                        let root = try access!.root(id)
                        if isSource { source = root } else { destination = root }
                    } catch { accessMessage = "A saved folder needs access again. Choose it again to restore permission." }
                }
            }
            reconcile()
        } catch { startupIssue = "FileTriage could not open its local data: \(error.localizedDescription)" }
    }

    var selectedCount: Int { plan?.proposals.filter { $0.included }.count ?? 0 }
    var blockedCount: Int { plan?.proposals.filter { $0.included && $0.issue != nil }.count ?? 0 }
    var canScan: Bool { source != nil && destination != nil && !busy && startupIssue == nil }
    var canApply: Bool { selectedCount > 0 && blockedCount == 0 && !busy && startupIssue == nil }
    var canShowPro: Bool { !busy && !showApply && !showRecovery && quickLookURL == nil }
    var canExportCSV: Bool { canShowPro && !showPro && (page == .history || plan != nil) }
    var focusedProposal: Proposal? { plan?.proposals.first { selection.contains($0.id) } }
    var focusedOperation: TriageOperation? { history.first { historySelection.contains($0.id) } }
    var filteredProposals: [Proposal] {
        (plan?.proposals ?? []).filter { search.isEmpty || ($0.snapshot.relativePath + " " + $0.destination).localizedCaseInsensitiveContains(search) }
    }
    var filteredHistory: [TriageOperation] {
        history.filter { (historyState == nil || $0.state == historyState) &&
            (search.isEmpty || ($0.originalPath + " " + $0.destinationPath + " " + $0.rule + " " + ($0.message ?? "")).localizedCaseInsensitiveContains(search)) }
    }

    func chooseFolder(source isSource: Bool) {
        guard !busy, let access else { return }
        let panel = NSOpenPanel()
        panel.title = isSource ? "Choose a folder to organize" : "Choose the destination folder"
        panel.prompt = "Choose folder"
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.allowsMultipleSelection = false; panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let grant = try access.remember(url)
            let root = try access.root(grant.id)
            if isSource { source = root } else { destination = root }
            UserDefaults.standard.set(grant.id.uuidString, forKey: isSource ? "sourceGrant" : "destinationGrant")
            invalidatePlan()
            accessMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func invalidatePlan() {
        plan = nil; report = nil; selection.removeAll()
        status = "Ready to scan · No files have been changed"
    }

    func scan() {
        guard canScan, let source, let destination else { return }
        let selectedTemplate = template
        let words = keywords.split(separator: ",").map(String.init)
        run("Scanning folder…") { engine, access in
            let leases = try access.leases(for: [source.grantID, destination.grantID])
            defer { withExtendedLifetime(leases) {} }
            self.selection.removeAll(); self.plan = nil
            let report = try await self.scanner.scan(root: source, excluding: destination) { count in
                await MainActor.run { self.status = "Scanned \(count.formatted()) entries…" }
            }
            self.report = report
            let plan = RuleEngine.makePlan(files: report.files, source: source, destination: destination,
                                           template: selectedTemplate, keywords: words)
            self.plan = try await engine.inspect(plan)
            if let first = self.plan?.proposals.first { self.selection = [first.id] }
            self.status = "\(report.files.count.formatted()) files scanned · \(report.skipped.formatted()) excluded · Nothing moved"
        }
    }

    func updateProposal(_ id: UUID, destination: String? = nil, included: Bool? = nil) {
        guard !busy, var plan, let index = plan.proposals.firstIndex(where: { $0.id == id }) else { return }
        if let destination { plan.proposals[index].destination = destination; plan.proposals[index].edited = true }
        if let included { plan.proposals[index].included = included }
        RuleEngine.validate(&plan)
        self.plan = plan
    }

    func includeSelection(_ included: Bool) {
        guard !busy, var plan else { return }
        for index in plan.proposals.indices where selection.contains(plan.proposals[index].id) {
            plan.proposals[index].included = included
        }
        RuleEngine.validate(&plan)
        self.plan = plan
    }

    func prepareApply() {
        guard canApply, let plan else { return }
        run("Checking destinations…") { engine, access in
            let leases = try access.leases(for: [plan.source.grantID, plan.destination.grantID])
            defer { withExtendedLifetime(leases) {} }
            self.plan = try await engine.inspect(plan)
            if self.blockedCount == 0 { self.showApply = true }
            self.status = self.blockedCount == 0 ? "Plan checked · Ready for your approval" : "Resolve highlighted conflicts or exclude those files"
        }
    }

    func apply() {
        guard let plan, canApply else { return }
        run("Organizing files…") { engine, access in
            let leases = try access.leases(for: [plan.source.grantID, plan.destination.grantID])
            defer { withExtendedLifetime(leases) {} }
            try await engine.apply(plan) { done, total in
                await MainActor.run {
                    self.progress = Double(done) / Double(max(total, 1))
                    self.status = "Processed \(done) of \(total) files"
                }
            }
            self.history = try await engine.history()
            let results = self.history.filter { $0.planID == plan.id }
            self.plan = nil; self.selection.removeAll(); self.page = .history; self.search = ""
            self.historySelection = Set(results.map(\.id))
            self.status = "\(results.filter { $0.state == .moved }.count) organized · \(results.filter { $0.state != .moved }.count) need attention"
        }
    }

    func prepareRecovery() {
        let entries = history.filter { historySelection.contains($0.id) && $0.state == .moved }
        guard !entries.isEmpty else { return }
        run("Checking recovery…") { engine, access in
            self.recoveryPreview = []
            for entry in entries {
                try Task.checkCancellation()
                do {
                    let leases = try access.leases(for: [entry.source.grantID, entry.destination.grantID])
                    defer { withExtendedLifetime(leases) {} }
                    let issue = await engine.recoveryIssue(for: entry)
                    self.recoveryPreview.append(RecoveryPreview(operation: entry, issue: issue))
                } catch { self.recoveryPreview.append(RecoveryPreview(operation: entry, issue: error.localizedDescription)) }
            }
            self.showRecovery = true
            self.status = "Recovery checked · Review before restoring files"
        }
    }

    func recover() {
        let entries = recoveryPreview.filter { $0.issue == nil }.map(\.operation)
        guard !entries.isEmpty else { return }
        run("Recovering files…") { engine, access in
            for (index, entry) in entries.enumerated() {
                if Task.isCancelled { break }
                do {
                    let leases = try access.leases(for: [entry.source.grantID, entry.destination.grantID])
                    defer { withExtendedLifetime(leases) {} }
                    try await engine.undo(ids: [entry.id])
                } catch {
                    // Journal failures halt the batch; keep unresolved intent available for reconciliation.
                    throw error
                }
                self.progress = Double(index + 1) / Double(entries.count)
            }
            self.history = try await engine.history()
            self.status = "Recovery finished · See each result in history"
        }
    }

    func reconcile() {
        run("Checking operation history…") { engine, access in
            var leases: [FolderLease] = []
            var authorized = Set<UUID>()
            for grant in access.grants {
                do { leases.append(try access.lease(grant.id)); authorized.insert(grant.id) }
                catch { self.accessMessage = "Some history folders need permission. Select an entry and restore its folder access." }
            }
            defer { withExtendedLifetime(leases) {} }
            try await engine.reconcile(authorizedGrantIDs: authorized)
            self.history = try await engine.history()
            self.status = "History checked · \(self.history.count) recorded operations"
        }
    }

    func restoreAccess(to root: FolderRoot) {
        guard !busy, let access else { return }
        let panel = NSOpenPanel()
        panel.title = "Restore access to \(root.url.lastPathComponent)"
        panel.message = "Choose the original folder: \(root.path)"
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let lease = try FolderLease(url: url)
            defer { withExtendedLifetime(lease) {} }
            let selected = try FolderRoot(grantID: root.grantID, url: url)
            guard selected.path == root.path, selected.identity.sameObject(as: root.identity) else {
                throw TriageError("Choose the original folder at its recorded path. Relocating a recovery root is not supported.")
            }
            _ = try access.remember(url, replacing: root.grantID)
            accessMessage = nil
            reconcile()
        } catch { errorMessage = error.localizedDescription }
    }

    func showPreview(_ proposal: Proposal) {
        guard let source = plan?.source, let access else { return }
        do {
            previewLease = try access.lease(source.grantID)
            guard try SafeFileSystem.snapshot(root: source, relative: proposal.snapshot.relativePath) == proposal.snapshot.identity else {
                throw TriageError("File changed since the scan. Scan again before previewing.")
            }
            quickLookURL = source.url.appendingPathComponent(proposal.snapshot.relativePath)
        } catch { previewLease = nil; errorMessage = error.localizedDescription }
    }

    func closePreview() { if quickLookURL == nil { previewLease = nil } }
    func cancel() { task?.cancel(); status = "Stopping after the current filesystem operation…" }

    func exportCSV() {
        guard canExportCSV else { return }
        guard pro.isUnlocked else { showPro = true; return }
        let content: String
        if page == .review, let plan { content = CSVExport.plan(plan) }
        else { content = CSVExport.history(filteredHistory) }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = page == .review ? "FileTriage-plan.csv" : "FileTriage-history.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard pro.isUnlocked else { showPro = true; return }
        do { try content.write(to: url, atomically: true, encoding: .utf8) }
        catch { errorMessage = error.localizedDescription }
    }

    func makeSample() {
        guard !busy, let access else { return }
        do {
            let base = dataDirectory.appendingPathComponent("Samples/\(UUID().uuidString)", isDirectory: true)
            let inbox = base.appendingPathComponent("Inbox", isDirectory: true)
            let organized = base.appendingPathComponent("Organized", isDirectory: true)
            try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: organized, withIntermediateDirectories: true)
            for index in 1...20 {
                let prefix = index.isMultiple(of: 2) ? "Acme" : "Research"
                try "Disposable FileTriage sample \(index).\nAll processing stays on your Mac.\n".write(
                    to: inbox.appendingPathComponent("\(prefix)-notes-\(index).txt"), atomically: true, encoding: .utf8)
            }
            // Generate a valid image for screenshot template and Quick Look exploration.
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 400,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor.systemMint.setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: 640, height: 400)).fill()
            ("A little order." as NSString).draw(at: NSPoint(x: 45, y: 180), withAttributes: [.font: NSFont.systemFont(ofSize: 48, weight: .semibold), .foregroundColor: NSColor.black])
            NSGraphicsContext.restoreGraphicsState()
            if let data = bitmap.representation(using: .png, properties: [:]) {
                try data.write(to: inbox.appendingPathComponent("Screenshot-sample.png"))
            }
            let sourceGrant = try access.remember(inbox)
            let destinationGrant = try access.remember(organized)
            source = try access.root(sourceGrant.id); destination = try access.root(destinationGrant.id)
            UserDefaults.standard.set(sourceGrant.id.uuidString, forKey: "sourceGrant")
            UserDefaults.standard.set(destinationGrant.id.uuidString, forKey: "destinationGrant")
            template = .documents; page = .review; invalidatePlan(); scan()
        } catch { errorMessage = error.localizedDescription }
    }

    private func run(_ title: String, action: @escaping @MainActor (OperationEngine, FolderAccess) async throws -> Void) {
        guard !busy, let engine, let access else { return }
        busy = true; status = title; progress = 0
        task = Task {
            defer { self.busy = false; self.task = nil }
            do { try await action(engine, access) }
            catch is CancellationError { self.status = "Cancelled · Completed operations remain in history" }
            catch {
                self.errorMessage = error.localizedDescription
                self.status = "Stopped · Check the message and operation history"
                do { self.history = try await engine.history() }
                catch { /* Keep the last visible history when the journal cannot be read. */ }
            }
        }
    }
}
