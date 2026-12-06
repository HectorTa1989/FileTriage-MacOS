import Foundation

public enum JournalBoundary: String, CaseIterable, Sendable {
    case beforeIntent, afterIntent, afterMove, afterOutcome
    case beforeUndoIntent, afterUndoIntent, afterUndoMove, afterUndoOutcome
}

/// Used by synthetic fixture tests to model process death without terminating the test runner.
public struct InjectedInterruption: Error, Sendable { public init() {} }

public actor OperationEngine {
    private let journal: OperationJournal
    private let fault: @Sendable (JournalBoundary) throws -> Void
    private var running = false

    public init(journalURL: URL, fault: @escaping @Sendable (JournalBoundary) throws -> Void = { _ in }) throws {
        journal = try OperationJournal(url: journalURL)
        self.fault = fault
    }

    public func history() throws -> [TriageOperation] { try journal.all() }

    public func inspect(_ input: Plan) throws -> Plan {
        var plan = input
        RuleEngine.validate(&plan)
        for index in plan.proposals.indices where plan.proposals[index].issue == nil {
            try Task.checkCancellation()
            do {
                guard plan.source.identity.device == plan.destination.identity.device else {
                    throw TriageError("Source and destination must be on the same volume.")
                }
                try SafeFileSystem.requireAbsent(root: plan.destination, relative: plan.proposals[index].destination)
            } catch { plan.proposals[index].issue = error.localizedDescription }
        }
        return plan
    }

    public func apply(_ input: Plan, progress: @Sendable (Int, Int) async -> Void = { _, _ in }) async throws {
        guard !running else { throw TriageError("An operation is already running.") }
        running = true
        defer { running = false }
        var plan = input
        RuleEngine.validate(&plan)
        let rows = plan.proposals.filter(\.included)
        let previous = try journal.all()
        for (index, row) in rows.enumerated() {
            if Task.isCancelled { break }
            // A completed or unresolved operation must never be replayed from the same plan.
            if previous.contains(where: { $0.planID == plan.id && $0.originalPath == row.snapshot.relativePath && $0.state != .failed }) {
                await progress(index + 1, rows.count); continue
            }
            let digest: String
            do {
                if let issue = row.issue { throw TriageError(issue) }
                guard plan.source.identity.device == plan.destination.identity.device else { throw TriageError("Cross-volume moves are excluded.") }
                try SafeFileSystem.requireAbsent(root: plan.destination, relative: row.destination)
                digest = try SafeFileSystem.digest(root: plan.source, relative: row.snapshot.relativePath, expected: row.snapshot.identity)
            } catch {
                if error is CancellationError { break }
                try journal.save(TriageOperation(plan: plan, proposal: row, digest: nil, state: .failed, message: error.localizedDescription))
                await progress(index + 1, rows.count)
                continue
            }
            var operation = TriageOperation(plan: plan, proposal: row, digest: digest)
            try fault(.beforeIntent)
            try journal.save(operation) // A journal failure stops the batch before mutation.
            try fault(.afterIntent)
            do {
                try Task.checkCancellation()
                try SafeFileSystem.move(from: plan.source, path: operation.originalPath, to: plan.destination,
                    newPath: operation.destinationPath, expected: operation.identity)
            } catch {
                operation.state = .needsReview
                operation.message = "Move did not complete cleanly: \(error.localizedDescription). Reconcile to check both locations."
                operation.updatedAt = Date()
                try journal.save(operation)
                await progress(index + 1, rows.count)
                continue
            }
            try fault(.afterMove)
            do {
                let observed = try SafeFileSystem.digest(root: operation.destination, relative: operation.destinationPath, expected: operation.identity)
                guard observed == digest else { throw TriageError("Content changed during the move.") }
                operation.state = .moved
                operation.message = nil
            } catch {
                operation.state = .needsReview
                operation.message = "File moved, but verification needs attention: \(error.localizedDescription)"
            }
            operation.updatedAt = Date()
            try journal.save(operation) // If this fails, leave durable intent for restart reconciliation.
            try fault(.afterOutcome)
            await progress(index + 1, rows.count)
        }
    }

    public func recoveryIssue(for operation: TriageOperation) -> String? {
        do { try validateRecovery(operation); return nil }
        catch { return error.localizedDescription }
    }

    private func validateRecovery(_ operation: TriageOperation) throws {
        guard operation.state == .moved, let digest = operation.digest else { throw TriageError("Only verified organized files can be recovered.") }
        try SafeFileSystem.requireAbsent(root: operation.source, relative: operation.originalPath)
        let observed = try SafeFileSystem.digest(root: operation.destination, relative: operation.destinationPath, expected: operation.identity)
        guard observed == digest else { throw TriageError("The organized file was edited. Recovery will not replace it.") }
    }

    public func undo(ids: Set<UUID>, progress: @Sendable (Int, Int) async -> Void = { _, _ in }) async throws {
        guard !running else { throw TriageError("An operation is already running.") }
        running = true
        defer { running = false }
        let entries = try journal.all().filter { ids.contains($0.id) }
        for (index, entry) in entries.enumerated() {
            if Task.isCancelled { break }
            var operation = entry
            do { try validateRecovery(operation) }
            catch {
                operation.recoveryAttempts.append(RecoveryAttempt(date: Date(), outcome: "Blocked: \(error.localizedDescription)"))
                operation.message = error.localizedDescription
                operation.updatedAt = Date()
                try journal.save(operation)
                await progress(index + 1, entries.count)
                continue
            }
            try fault(.beforeUndoIntent)
            operation.state = .undoIntent
            operation.pendingRecovery = true
            operation.updatedAt = Date()
            try journal.save(operation)
            try fault(.afterUndoIntent)
            do {
                try SafeFileSystem.move(from: operation.destination, path: operation.destinationPath,
                    to: operation.source, newPath: operation.originalPath, expected: operation.identity)
            } catch {
                operation.state = .needsReview
                operation.message = "Recovery interrupted: \(error.localizedDescription)"
                operation.recoveryAttempts.append(RecoveryAttempt(date: Date(), outcome: operation.message!))
                operation.updatedAt = Date()
                try journal.save(operation)
                await progress(index + 1, entries.count)
                continue
            }
            try fault(.afterUndoMove)
            do {
                guard try SafeFileSystem.digest(root: operation.source, relative: operation.originalPath, expected: operation.identity) == operation.digest else {
                    throw TriageError("Recovered content does not match the journal.")
                }
                operation.state = .undone
                operation.message = nil
                operation.recoveryAttempts.append(RecoveryAttempt(date: Date(), outcome: "Recovered to original location."))
            } catch {
                operation.state = .needsReview
                operation.message = "Recovery moved the file but verification failed: \(error.localizedDescription)"
            }
            operation.updatedAt = Date()
            try journal.save(operation)
            try fault(.afterUndoOutcome)
            await progress(index + 1, entries.count)
        }
    }

    /// Read and classify interrupted operations; never replay a move automatically.
    /// Only entries whose folder grants are currently active may be inspected.
    public func reconcile(authorizedGrantIDs: Set<UUID>) throws {
        guard !running else { throw TriageError("Wait for the current batch before reconciling.") }
        for var operation in try journal.all() where [.intent, .undoIntent, .needsReview].contains(operation.state) {
            try Task.checkCancellation()
            guard authorizedGrantIDs.contains(operation.source.grantID), authorizedGrantIDs.contains(operation.destination.grantID),
                  let digest = operation.digest else { continue }
            let atSource = (try? SafeFileSystem.digest(root: operation.source, relative: operation.originalPath, expected: operation.identity)) == digest
            let atDestination = (try? SafeFileSystem.digest(root: operation.destination, relative: operation.destinationPath, expected: operation.identity)) == digest
            let sourceAbsent = isAbsent(root: operation.source, relative: operation.originalPath)
            let destinationAbsent = isAbsent(root: operation.destination, relative: operation.destinationPath)
            try Task.checkCancellation()
            if atDestination && sourceAbsent {
                operation.state = .moved
                operation.message = "Reconciled: verified file is at its organized location."
            } else if atSource && destinationAbsent {
                operation.state = operation.pendingRecovery ? .undone : .failed
                operation.message = "Reconciled: verified file is at its original location."
            } else {
                operation.state = .needsReview
                operation.message = "Could not establish one safe location. Check folder permissions and both paths; no files were changed."
            }
            operation.updatedAt = Date()
            try journal.save(operation)
        }
    }

    private func isAbsent(root: FolderRoot, relative: String) -> Bool {
        do { try SafeFileSystem.requireAbsent(root: root, relative: relative); return true }
        catch { return false }
    }
}
