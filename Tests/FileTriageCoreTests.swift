import XCTest
import Foundation
import Darwin
@testable import FileTriageCore

final class Fixture {
    let base: URL
    let source: FolderRoot
    let destination: FolderRoot
    let journalURL: URL

    init() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("FileTriageTests-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        let inbox = base.appendingPathComponent("Inbox", isDirectory: true)
        let outbox = base.appendingPathComponent("Organized", isDirectory: true)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outbox, withIntermediateDirectories: true)
        source = try FolderRoot(grantID: UUID(), url: inbox)
        destination = try FolderRoot(grantID: UUID(), url: outbox)
        journalURL = base.appendingPathComponent("journal.sqlite")
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    func write(_ path: String, content: String = "Synthetic fixture content", root: FolderRoot? = nil) throws {
        let url = (root ?? source).url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: false, encoding: .utf8)
    }

    func plan(template: Template = .documents, keywords: [String] = []) async throws -> Plan {
        let report = try await Scanner().scan(root: source, excluding: destination)
        return RuleEngine.makePlan(files: report.files, source: source, destination: destination, template: template, keywords: keywords)
    }

    func contents(_ path: String, root: FolderRoot? = nil) throws -> String {
        try String(contentsOf: (root ?? source).url.appendingPathComponent(path), encoding: .utf8)
    }
}

private final class FaultCounter: @unchecked Sendable {
    let boundary: JournalBoundary
    let target: Int
    private var count = 0
    private let lock = NSLock()
    init(_ boundary: JournalBoundary, target: Int) { self.boundary = boundary; self.target = target }
    func check(_ observed: JournalBoundary) throws {
        lock.lock(); defer { lock.unlock() }
        guard observed == boundary else { return }
        defer { count += 1 }
        if count == target { throw InjectedInterruption() }
    }
}

final class FileTriageCoreTests: XCTestCase {
    func testUnicodeRoundTripAndDurableHistory() async throws {
        let fixture = try Fixture()
        try fixture.write("รายงาน-café.txt", content: "Original Unicode content")
        let plan = try await fixture.plan()
        XCTAssertEqual(plan.proposals.count, 1)
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(plan)
        let reopened = try OperationEngine(journalURL: fixture.journalURL)
        let moved = try await reopened.history()
        XCTAssertEqual(moved.map(\.state), [.moved])
        XCTAssertEqual(try fixture.contents("Documents/Text/รายงาน-café.txt", root: fixture.destination), "Original Unicode content")
        try await reopened.undo(ids: Set(moved.map(\.id)))
        let recovered = try await reopened.history()
        XCTAssertEqual(recovered.map(\.state), [.undone])
        XCTAssertEqual(recovered[0].recoveryAttempts.count, 1)
        XCTAssertEqual(try fixture.contents("รายงาน-café.txt"), "Original Unicode content")
    }

    func testExistingDestinationNeverOverwritten() async throws {
        let fixture = try Fixture()
        try fixture.write("report.txt", content: "Source")
        let plan = try await fixture.plan()
        try fixture.write("Documents/Text/report.txt", content: "Existing", root: fixture.destination)
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(plan)
        let history = try await engine.history()
        XCTAssertEqual(history.map(\.state), [.failed])
        XCTAssertEqual(try fixture.contents("report.txt"), "Source")
        XCTAssertEqual(try fixture.contents("Documents/Text/report.txt", root: fixture.destination), "Existing")
    }

    func testChangedSourceIsNotMoved() async throws {
        let fixture = try Fixture()
        try fixture.write("report.txt")
        let plan = try await fixture.plan()
        try fixture.write("report.txt", content: "Different and much longer content after scanning")
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(plan)
        let history = try await engine.history()
        XCTAssertEqual(history.map(\.state), [.failed])
        XCTAssertEqual(try fixture.contents("report.txt"), "Different and much longer content after scanning")
    }

    func testRecoveryRefusesExternalEditEvenWithRestoredSizeAndTimestamp() async throws {
        let fixture = try Fixture()
        try fixture.write("note.txt", content: "before")
        let plan = try await fixture.plan()
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(plan)
        let moved = try await engine.history()
        let operation = try XCTUnwrap(moved.first)
        let url = fixture.destination.url.appendingPathComponent(operation.destinationPath)
        // In-place edit keeps inode. Restore nanosecond mtime to make digest the decisive check.
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: Data("edited".utf8)); try handle.close()
        var times = [timespec(tv_sec: 0, tv_nsec: Int(UTIME_OMIT)),
                     timespec(tv_sec: Int(operation.identity.modifiedSeconds), tv_nsec: Int(operation.identity.modifiedNanos))]
        let result = times.withUnsafeBufferPointer { utimensat(AT_FDCWD, url.path, $0.baseAddress!, 0) }
        XCTAssertEqual(result, 0)
        try await engine.undo(ids: [operation.id])
        let after = try await engine.history()
        XCTAssertEqual(after[0].state, .moved)
        XCTAssertEqual(after[0].recoveryAttempts.count, 1)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "edited")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.source.url.appendingPathComponent("note.txt").path))
    }

    func testRecoveryPreservesOccupiedOriginalPath() async throws {
        let fixture = try Fixture()
        try fixture.write("note.txt", content: "Original")
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(fixture.plan())
        let moved = try await engine.history()
        try fixture.write("note.txt", content: "New file")
        try await engine.undo(ids: Set(moved.map(\.id)))
        XCTAssertEqual(try fixture.contents("note.txt"), "New file")
        XCTAssertEqual(try fixture.contents("Documents/Text/note.txt", root: fixture.destination), "Original")
    }

    func testSymlinkDestinationParentIsRejected() async throws {
        let fixture = try Fixture()
        try fixture.write("note.txt")
        let outside = fixture.base.appendingPathComponent("Outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: fixture.destination.url.appendingPathComponent("Documents"), withDestinationURL: outside)
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(fixture.plan())
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outside.path), [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.source.url.appendingPathComponent("note.txt").path))
    }

    func testDanglingSymlinkDestinationIsNotOverwritten() async throws {
        let fixture = try Fixture()
        try fixture.write("note.txt")
        let folder = fixture.destination.url.appendingPathComponent("Documents/Text")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = fixture.base.appendingPathComponent("Missing.txt")
        let link = folder.appendingPathComponent("note.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(fixture.plan())
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), target.path)
    }

    func testScanExcludesPackagesHiddenFilesAndSymlinks() async throws {
        let fixture = try Fixture()
        try fixture.write("visible.txt")
        try fixture.write(".hidden.txt")
        try fixture.write("Example.app/inside.txt")
        try FileManager.default.createSymbolicLink(at: fixture.source.url.appendingPathComponent("link.txt"),
            withDestinationURL: fixture.source.url.appendingPathComponent("visible.txt"))
        let report = try await Scanner().scan(root: fixture.source, excluding: fixture.destination)
        XCTAssertEqual(report.files.map(\.name), ["visible.txt"])
        XCTAssertGreaterThanOrEqual(report.skipped, 2)
    }

    func testCaseFoldedCollisionAndEditedTraversalAreBlocked() async throws {
        let fixture = try Fixture()
        try fixture.write("one.txt"); try fixture.write("two.txt")
        var plan = try await fixture.plan()
        guard plan.proposals.count >= 2 else {
            throw XCTSkip("The filesystem fixture did not produce two document proposals on this runner.")
        }
        plan.proposals[0].destination = "Documents/Report.txt"
        plan.proposals[1].destination = "Documents/REPORT.txt"
        RuleEngine.validate(&plan)
        XCTAssertTrue(plan.proposals.allSatisfy { $0.issue != nil })
        plan.proposals[0].included = false
        RuleEngine.validate(&plan)
        XCTAssertNil(plan.proposals[1].issue)
        plan.proposals[1].destination = "../escape.txt"
        RuleEngine.validate(&plan)
        XCTAssertNotNil(plan.proposals[1].issue)
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(plan)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.base.appendingPathComponent("escape.txt").path))
    }

    func testTemplatesMatchOnlyTheirExplicitRules() async throws {
        let fixture = try Fixture()
        try fixture.write("Acme-research.txt")
        try fixture.write("Screenshot-sample.png")
        try fixture.write("holiday.png")
        let projects = try await fixture.plan(template: .projects, keywords: ["research", "Acme"])
        XCTAssertEqual(projects.proposals.map(\.destination), ["Projects/research/Acme-research.txt"])
        let screenshots = try await fixture.plan(template: .screenshots)
        XCTAssertEqual(screenshots.proposals.count, 1)
        XCTAssertTrue(screenshots.proposals[0].explanation.contains("UTC"))
    }

    func testExcludedRowsNeverMoveAndCSVQuotesUnsafeCells() async throws {
        let fixture = try Fixture()
        try fixture.write("note,quoted.txt")
        var plan = try await fixture.plan()
        plan.proposals[0].included = false
        plan.proposals[0].explanation = "=HYPERLINK(\"bad\")"
        let csv = CSVExport.plan(plan)
        XCTAssertTrue(csv.contains("\"'=HYPERLINK(\"\"bad\"\")\""))
        XCTAssertTrue(csv.contains("note,quoted.txt"))
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(plan)
        let history = try await engine.history()
        XCTAssertTrue(history.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.source.url.appendingPathComponent("note,quoted.txt").path))
    }

    func testJournalFailurePreventsEngineStartup() throws {
        let fixture = try Fixture()
        // Opening a directory as a SQLite file must fail closed.
        XCTAssertThrowsError(try OperationEngine(journalURL: fixture.source.url))
    }

    func testLockedFileIsExcludedAndNeverMoved() async throws {
        let fixture = try Fixture()
        try fixture.write("locked.txt")
        let url = fixture.source.url.appendingPathComponent("locked.txt")
        guard chflags(url.path, UInt32(UF_IMMUTABLE)) == 0 else { throw XCTSkip("Cannot set BSD file flags on this test volume") }
        defer { _ = chflags(url.path, 0) }
        let report = try await Scanner().scan(root: fixture.source, excluding: fixture.destination)
        XCTAssertTrue(report.files.isEmpty)
        XCTAssertEqual(report.skipped, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testPermissionRevocationProducesARecordedFailure() async throws {
        guard geteuid() != 0 else { throw XCTSkip("Permission test must not run as root") }
        let fixture = try Fixture()
        try fixture.write("private.txt")
        let plan = try await fixture.plan()
        let url = fixture.source.url.appendingPathComponent("private.txt")
        XCTAssertEqual(chmod(url.path, 0), 0)
        defer { _ = chmod(url.path, 0o600) }
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(plan)
        let history = try await engine.history()
        XCTAssertEqual(history.map(\.state), [.failed])
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testReplacedRootIsRejected() async throws {
        let fixture = try Fixture()
        try fixture.write("note.txt")
        let plan = try await fixture.plan()
        try FileManager.default.moveItem(at: fixture.source.url, to: fixture.base.appendingPathComponent("OriginalInbox"))
        try FileManager.default.createDirectory(at: fixture.source.url, withIntermediateDirectories: true)
        try fixture.write("note.txt", content: "Replacement folder file")
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(plan)
        let history = try await engine.history()
        XCTAssertEqual(history.map(\.state), [.failed])
        XCTAssertEqual(try fixture.contents("note.txt"), "Replacement folder file")
    }

    func testScanCanBeCancelledBetweenIOOperations() async throws {
        let fixture = try Fixture()
        for index in 0..<200 { try fixture.write("sample-\(index).txt") }
        let task = Task {
            try await Scanner().scan(root: fixture.source, excluding: fixture.destination) { _ in
                while !Task.isCancelled { await Task.yield() }
            }
        }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelled scan unexpectedly completed") }
        catch is CancellationError { }
    }

    func testOptionalTenThousandFileBenchmark() async throws {
        guard ProcessInfo.processInfo.environment["FILETRIAGE_BENCHMARK"] == "1" else {
            throw XCTSkip("Set FILETRIAGE_BENCHMARK=1 to run the 10000-file hardware benchmark")
        }
        let fixture = try Fixture()
        for index in 0..<10_000 { try fixture.write("benchmark-\(index).txt") }
        let start = ContinuousClock.now
        let report = try await Scanner().scan(root: fixture.source, excluding: fixture.destination)
        let elapsed = start.duration(to: .now)
        XCTAssertEqual(report.files.count, 10_000)
        print("FileTriage benchmark: \(report.files.count) entries in \(elapsed); \(ProcessInfo.processInfo.operatingSystemVersionString); CPUs: \(ProcessInfo.processInfo.processorCount)")
    }

    func testInterruptedHundredFileBatchesPreserveAllContent() async throws {
        for boundary in JournalBoundary.allCases {
            for position in [0, 49, 99] {
                let fixture = try Fixture()
                for index in 0..<100 { try fixture.write("fixture-\(index).txt", content: "Unique synthetic payload \(index)") }
                let plan = try await fixture.plan()
                let counter = FaultCounter(boundary, target: position)
                let engine = try OperationEngine(journalURL: fixture.journalURL, fault: { try counter.check($0) })
                let isUndo = boundary.rawValue.contains("Undo")
                do {
                    try await engine.apply(plan)
                    if isUndo {
                        let history = try await engine.history()
                        try await engine.undo(ids: Set(history.map(\.id)))
                    }
                    XCTFail("Expected simulated interruption at \(boundary), item \(position)")
                } catch is InjectedInterruption { /* model process death at the durable boundary */ }
                let reopened = try OperationEngine(journalURL: fixture.journalURL)
                try await reopened.reconcile(authorizedGrantIDs: [fixture.source.grantID, fixture.destination.grantID])
                let reconciled = try await reopened.history()
                XCTAssertFalse(reconciled.contains { [.intent, .undoIntent, .needsReview].contains($0.state) }, "\(boundary), \(position)")
                for index in 0..<100 {
                    let source = try? fixture.contents("fixture-\(index).txt")
                    let destination = try? fixture.contents("Documents/Text/fixture-\(index).txt", root: fixture.destination)
                    XCTAssertNotEqual(source == nil, destination == nil, "Exactly one copy must exist: \(boundary), \(index)")
                    XCTAssertEqual(source ?? destination, "Unique synthetic payload \(index)")
                }
            }
        }
    }

    func testCompletedPlanCannotReplayAfterUndo() async throws {
        let fixture = try Fixture()
        try fixture.write("note.txt")
        let plan = try await fixture.plan()
        let engine = try OperationEngine(journalURL: fixture.journalURL)
        try await engine.apply(plan)
        let moved = try await engine.history()
        try await engine.undo(ids: Set(moved.map(\.id)))
        try await engine.apply(plan)
        let history = try await engine.history()
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(history[0].state, .undone)
    }
}
