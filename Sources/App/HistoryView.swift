import SwiftUI
#if SWIFT_PACKAGE
import FileTriageCore
#endif

@MainActor
struct HistoryView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 17) {
                Text("EVERY CHANGE, ACCOUNTED FOR").font(.system(size: 10, weight: .semibold)).tracking(1.4).foregroundStyle(Color.triageAccent)
                HStack {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("A clear path back.").font(.system(size: 29, weight: .semibold, design: .rounded))
                        Text("Review past moves and recover files when it’s safe.").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: model.reconcile) { Image(systemName: "arrow.clockwise") }
                        .help("Reconcile interrupted moves with the filesystem").disabled(model.busy)
                }
                HStack {
                    SearchField(text: $model.search, placeholder: "Search paths, rules, or outcomes")
                    Picker("Status", selection: $model.historyState) {
                        Text("All states").tag(nil as OperationState?)
                        ForEach(OperationState.allCases, id: \.self) { state in Text(state.title).tag(Optional(state)) }
                    }.labelsHidden().frame(width: 145).accessibilityLabel("Filter history by state")
                }
            }.padding(24)
            if model.history.isEmpty {
                ContentUnavailableView("Your history starts here", systemImage: "clock.arrow.circlepath",
                    description: Text("Organized files appear here with their original paths, outcomes, and recovery options."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(model.filteredHistory, selection: $model.historySelection) {
                    TableColumn("File") { operation in
                        VStack(alignment: .leading, spacing: 5) {
                            Text((operation.originalPath as NSString).lastPathComponent).font(.system(size: 12, weight: .medium))
                            Text(operation.updatedAt, format: .dateTime.month(.abbreviated).day().hour().minute()).font(.caption2).foregroundStyle(.secondary)
                        }.padding(.vertical, 8)
                    }.width(min: 150, ideal: 210)
                    TableColumn("Destination") { operation in
                        Text(operation.destinationPath).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                    }.width(min: 120, ideal: 220)
                    TableColumn("Outcome") { operation in StateBadge(state: operation.state) }.width(135)
                }
                .contextMenu {
                    Button("Review recovery…", action: model.prepareRecovery).disabled(model.busy || model.historySelection.isEmpty)
                }
            }
            HStack {
                Text("\(model.filteredHistory.count) operations").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(action: model.prepareRecovery) { Label("Review recovery", systemImage: "arrow.uturn.backward") }
                    .controlSize(.large).disabled(model.busy || !model.history.contains { model.historySelection.contains($0.id) && $0.state == .moved })
            }.padding(20)
        }
    }
}

@MainActor
struct StateBadge: View {
    let state: OperationState
    private var color: Color {
        switch state {
        case .moved, .undone: return .triageAccent
        case .failed, .needsReview: return .orange
        case .intent, .undoIntent: return .secondary
        }
    }
    var body: some View {
        Text(state.title).font(.system(size: 10, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 5).background(color.opacity(0.10), in: Capsule())
    }
}

@MainActor
struct InspectorView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text(model.page == .review ? "FILE DETAILS" : "OPERATION DETAILS")
                        .font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "sidebar.right").foregroundStyle(.tertiary)
                }
                if model.page == .review, let row = model.focusedProposal { proposalDetails(row) }
                else if model.page == .history, let operation = model.focusedOperation { operationDetails(operation) }
                else {
                    VStack(spacing: 14) {
                        Image(systemName: "doc.text.magnifyingglass").font(.system(size: 36, weight: .light)).foregroundStyle(.tertiary)
                        Text("The details make\nthe difference.").font(.title3.weight(.medium)).multilineTextAlignment(.center)
                        Text("Select a file to see its path,\nmatching rule, and available actions.")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity).padding(.top, 100)
                }
            }.padding(22)
        }.background(Color.triageSurface.opacity(0.45))
    }

    @ViewBuilder private func proposalDetails(_ row: Proposal) -> some View {
        VStack(spacing: 15) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Color.triageAccent.opacity(0.06)).frame(height: 145)
                Image(systemName: ["png", "jpg", "jpeg", "heic"].contains(row.snapshot.fileExtension) ? "photo" : "doc.text")
                    .font(.system(size: 54, weight: .ultraLight)).foregroundStyle(Color.triageAccent)
            }
            Text(row.snapshot.name).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center).textSelection(.enabled)
            Button { model.showPreview(row) } label: { Label("Quick Look", systemImage: "eye") }
                .controlSize(.small).disabled(model.busy).help("Preview file · Space")
        }.frame(maxWidth: .infinity)
        HStack {
            detailValue("SIZE", value: ByteCountFormatter.string(fromByteCount: row.snapshot.identity.size, countStyle: .file))
            Spacer()
            detailValue("MODIFIED", value: row.snapshot.modifiedAt.formatted(date: .abbreviated, time: .omitted))
        }
        Divider()
        pathSection("FROM", path: model.plan?.source.url.appendingPathComponent(row.snapshot.relativePath).path ?? row.snapshot.relativePath)
        VStack(alignment: .leading, spacing: 9) {
            eyebrow("MOVE TO · EDITABLE")
            Text(model.plan?.destination.path ?? "").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            TextField("Relative folder/file name", text: Binding(
                get: { model.plan?.proposals.first { $0.id == row.id }?.destination ?? row.destination },
                set: { model.updateProposal(row.id, destination: $0) }), axis: .vertical)
                .font(.system(size: 12, design: .monospaced)).lineLimit(2...6).textFieldStyle(.roundedBorder)
                .disabled(model.busy).accessibilityLabel("Destination folder and file name")
            Text("Edit the folder or name. Keep the file extension to preserve its usual app association.")
                .font(.caption).foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 10) {
            Label("Why this move?", systemImage: "sparkle.magnifyingglass").font(.callout.weight(.medium)).foregroundStyle(Color.triageAccent)
            Text(row.explanation).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Rule version 1 · Deterministic matching").font(.caption2).foregroundStyle(.tertiary)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.triageAccent.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
        if let issue = row.issue {
            Label(issue, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        Toggle("Include this move", isOn: Binding(get: { row.included }, set: { model.updateProposal(row.id, included: $0) }))
            .toggleStyle(.switch).controlSize(.small).disabled(model.busy)
        if model.selection.count > 1 { Text("\(model.selection.count) rows highlighted. Details show the first; use the checklist menu to include or exclude all.").font(.caption).foregroundStyle(.secondary) }
    }

    @ViewBuilder private func operationDetails(_ operation: TriageOperation) -> some View {
        Text((operation.originalPath as NSString).lastPathComponent).font(.title3.weight(.semibold)).textSelection(.enabled)
        StateBadge(state: operation.state)
        pathSection("ORIGINAL LOCATION", path: operation.source.url.appendingPathComponent(operation.originalPath).path)
        pathSection("ORGANIZED LOCATION", path: operation.destination.url.appendingPathComponent(operation.destinationPath).path)
        Divider()
        detailValue("MATCHING RULE", value: operation.rule)
        detailValue("LAST UPDATED", value: operation.updatedAt.formatted(date: .abbreviated, time: .standard))
        if let message = operation.message { Label(message, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
        if !operation.recoveryAttempts.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                eyebrow("RECOVERY ATTEMPTS")
                ForEach(Array(operation.recoveryAttempts.enumerated()), id: \.offset) { _, attempt in
                    Text("\(attempt.date.formatted(date: .abbreviated, time: .shortened)) · \(attempt.outcome)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        if operation.state == .moved {
            Button(action: model.prepareRecovery) { Label("Review recovery", systemImage: "arrow.uturn.backward") }.disabled(model.busy)
        }
        VStack(alignment: .leading, spacing: 8) {
            eyebrow("FOLDER PERMISSIONS")
            Button("Restore source access…") { model.restoreAccess(to: operation.source) }
            Button("Restore destination access…") { model.restoreAccess(to: operation.destination) }
        }.controlSize(.small).disabled(model.busy)
        Text("Recovery checks identity, content, and the original path. External edits or conflicts can block it. It is not a backup.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func eyebrow(_ text: String) -> some View { Text(text).font(.system(size: 9, weight: .semibold)).tracking(1).foregroundStyle(.secondary) }
    private func detailValue(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 7) { eyebrow(title); Text(value).font(.caption).textSelection(.enabled) }
    }
    private func pathSection(_ title: String, path: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            eyebrow(title)
            Text(path).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

@MainActor
struct ApplySheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 32)).foregroundStyle(Color.triageAccent)
            Text("Organize \(model.selectedCount) files?").font(.title2.weight(.semibold))
            Text("Only included files will move. FileTriage will check each source and destination again, record each result, and keep eligible moves available for recovery.").foregroundStyle(.secondary)
            if let destination = model.plan?.destination { Text(destination.path).font(.callout.monospaced()).textSelection(.enabled) }
            Label("Existing files are never overwritten.", systemImage: "checkmark.shield").font(.callout).foregroundStyle(Color.triageAccent)
            HStack {
                Button("Keep reviewing", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Organize \(model.selectedCount) files") { dismiss(); model.apply() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!model.canApply)
            }.padding(.top, 10)
        }.padding(30).frame(width: 470)
    }
}

@MainActor
struct RecoverySheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    private var eligibleCount: Int { model.recoveryPreview.filter { $0.issue == nil }.count }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Review recovery", systemImage: "arrow.uturn.backward.circle").font(.title2.weight(.semibold))
            Text("\(eligibleCount) of \(model.recoveryPreview.count) files can return to their original locations. Checks run again immediately before each move.")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(model.recoveryPreview) { row in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: row.issue == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(row.issue == nil ? Color.triageAccent : Color.orange)
                            VStack(alignment: .leading, spacing: 5) {
                                Text((row.operation.originalPath as NSString).lastPathComponent).font(.callout.weight(.medium))
                                Text(row.issue ?? "Return to \(row.operation.source.path)/\(row.operation.originalPath)")
                                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.padding(14)
            }.frame(maxHeight: 320).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Recover \(eligibleCount) files") { dismiss(); model.recover() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(eligibleCount == 0 || model.busy)
            }
        }.padding(28).frame(width: 530)
    }
}
