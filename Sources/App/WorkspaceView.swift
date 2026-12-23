import SwiftUI
import QuickLook
#if SWIFT_PACKAGE
import FileTriageCore
#endif

@MainActor
struct WorkspaceView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var pro: ProStore

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 240, ideal: 260, max: 320)
        } content: {
            VStack(spacing: 0) {
                if let issue = model.startupIssue { banner(issue, symbol: "exclamationmark.octagon", color: .red) }
                if let issue = model.accessMessage { banner(issue, symbol: "lock", color: .orange) }
                if model.page == .review { ReviewView(model: model) }
                else { HistoryView(model: model) }
                Divider()
                HStack(spacing: 8) {
                    if model.busy { ProgressView().controlSize(.small) }
                    else { Image(systemName: "checkmark.shield").foregroundStyle(Color.triageAccent) }
                    Text(model.status).font(.caption).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if model.busy {
                        if model.progress > 0 {
                            ProgressView(value: model.progress).frame(width: 80)
                                .accessibilityLabel("Batch progress")
                        }
                        Button("Stop", action: model.cancel).controlSize(.small)
                    }
                }
                .foregroundStyle(.secondary).padding(.horizontal, 20).padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
            .navigationSplitViewColumnWidth(min: 490, ideal: 740)
        } detail: {
            InspectorView(model: model)
                .navigationSplitViewColumnWidth(min: 275, ideal: 310, max: 440)
        }
        .navigationTitle("FileTriage")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Label("On your Mac", systemImage: "internaldrive").font(.caption).foregroundStyle(.secondary)
                Button(action: model.exportCSV) {
                    Label("Export CSV", systemImage: pro.isUnlocked ? "square.and.arrow.up" : "lock")
                }
                .help(pro.isUnlocked ? "Export the plan or filtered history as CSV" : "CSV export is included in FileTriage Pro")
                .disabled(!model.canExportCSV)
                Button { model.showPro = true } label: {
                    Label("FileTriage Pro", systemImage: pro.isUnlocked ? "checkmark.seal" : "sparkles")
                }
                .help("View FileTriage Pro and restore purchases")
                .disabled(!model.canShowPro || model.showPro)
            }
        }
        .quickLookPreview($model.quickLookURL)
        .onChange(of: model.quickLookURL) { _, _ in model.closePreview() }
        .onChange(of: model.page) { _, _ in model.search = "" }
        .alert("FileTriage needs your attention", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) { model.errorMessage = nil }
            } message: { Text(model.errorMessage ?? "") }
        .sheet(isPresented: $model.showApply) { ApplySheet(model: model) }
        .sheet(isPresented: $model.showRecovery) { RecoverySheet(model: model) }
        .sheet(isPresented: $model.showPro) { ProPaywall(store: pro) }
    }

    private func banner(_ text: String, symbol: String, color: Color) -> some View {
        Label(text, systemImage: symbol).font(.callout).foregroundStyle(color)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(color.opacity(0.08))
    }
}

@MainActor
struct SidebarView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 25) {
                HStack(spacing: 11) {
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 24, weight: .medium))
                        .foregroundStyle(Color.triageAccent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("FileTriage").font(.system(size: 19, weight: .semibold))
                        Text("A place for everything.").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.top, 14)

                VStack(spacing: 5) {
                    pageButton(.review, symbol: "tray.full", badge: model.plan?.proposals.count)
                    pageButton(.history, symbol: "clock.arrow.circlepath", badge: model.history.count)
                }

                VStack(alignment: .leading, spacing: 12) {
                    sectionLabel("01", title: "YOUR FOLDERS")
                    folderButton(title: "Source", root: model.source, symbol: "tray.and.arrow.down", isSource: true)
                    folderButton(title: "Destination", root: model.destination, symbol: "folder", isSource: false)
                }
                VStack(alignment: .leading, spacing: 12) {
                    sectionLabel("02", title: "CHOOSE A TEMPLATE")
                    ForEach(Template.allCases) { template in
                        Button {
                            model.template = template; model.invalidatePlan(); model.page = .review
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: template.symbol).font(.system(size: 16)).frame(width: 21).padding(.top, 1)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(template.title).font(.system(size: 12, weight: .semibold))
                                    Text(template.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                                if model.template == template { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.triageAccent) }
                            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(model.template == template ? Color.triageAccent.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(model.template == template ? Color.triageAccent.opacity(0.25) : Color.secondary.opacity(0.12)))
                        }.buttonStyle(.plain).disabled(model.busy)
                            .accessibilityAddTraits(model.template == template ? .isSelected : [])
                    }
                    if model.template == .projects {
                        TextField("Keywords, separated by commas", text: $model.keywords, axis: .vertical)
                            .textFieldStyle(.roundedBorder).lineLimit(2...5).disabled(model.busy)
                            .onChange(of: model.keywords) { _, _ in model.invalidatePlan() }
                            .accessibilityLabel("Project keywords separated by commas")
                        Text("First matching word wins. Matches file names only.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Label("Local by design", systemImage: "lock.shield").font(.caption.weight(.semibold)).foregroundStyle(Color.triageAccent)
                    Text("No account. No uploads. Every move starts with your approval.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.triageAccent.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
            }.padding(18)
        }
    }

    private func sectionLabel(_ number: String, title: String) -> some View {
        HStack(spacing: 8) {
            Text(number).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Color.triageAccent)
            Text(title).font(.system(size: 10, weight: .semibold)).tracking(1.1).foregroundStyle(.secondary)
        }
    }

    private func pageButton(_ page: WorkspacePage, symbol: String, badge: Int?) -> some View {
        Button { model.page = page } label: {
            HStack {
                Label(page.rawValue, systemImage: symbol).font(.system(size: 13, weight: .medium))
                Spacer()
                if let badge, badge > 0 { Text(badge.formatted()).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }.padding(.horizontal, 12).padding(.vertical, 10)
                .background(model.page == page ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).accessibilityAddTraits(model.page == page ? .isSelected : [])
    }

    private func folderButton(title: String, root: FolderRoot?, symbol: String, isSource: Bool) -> some View {
        Button { model.chooseFolder(source: isSource) } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(Color.triageAccent).frame(width: 22)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                    Text(root?.url.lastPathComponent ?? "Choose folder…").font(.system(size: 12, weight: .medium)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(.tertiary)
            }.padding(12).background(Color.triageSurface, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).disabled(model.busy).help(root?.path ?? "Select a local folder")
            .accessibilityLabel("\(title): \(root?.path ?? "Choose folder")")
    }
}

@MainActor
struct ReviewView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Text("REVIEW BEFORE YOU MOVE").font(.system(size: 10, weight: .semibold)).tracking(1.4).foregroundStyle(Color.triageAccent)
                    Spacer()
                    Text("\(model.template.title)").font(.caption).foregroundStyle(.secondary)
                }
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(model.plan == nil ? "Make room for clarity." : "Review your plan.")
                            .font(.system(size: 29, weight: .semibold, design: .rounded))
                        Text(model.plan == nil ? "A calmer folder starts with a clear plan." : "You decide what moves. Every change has a way back.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: model.scan) { Label(model.plan == nil ? "Scan folder" : "Scan again", systemImage: "arrow.clockwise") }
                        .disabled(!model.canScan).controlSize(.large)
                }
                if let plan = model.plan {
                    HStack(spacing: 10) {
                        MetricCard(value: "\(plan.proposals.count)", title: "proposed moves", symbol: "arrow.turn.down.right")
                        MetricCard(value: "\(model.selectedCount)", title: "included", symbol: "checkmark.circle")
                        MetricCard(value: "\(model.blockedCount)", title: "conflicts", symbol: "exclamationmark.circle", warning: model.blockedCount > 0)
                    }.padding(.top, 5)
                }
            }.padding(24)
            if let plan = model.plan {
                if plan.proposals.isEmpty {
                    ContentUnavailableView("No matching files", systemImage: "line.3.horizontal.decrease.circle",
                        description: Text("Try another template or different keywords, then scan again. \(model.report?.files.count ?? 0) eligible files were found."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack {
                        SearchField(text: $model.search, placeholder: "Find a file or destination")
                        Menu {
                            Button("Include highlighted rows") { model.includeSelection(true) }
                            Button("Exclude highlighted rows") { model.includeSelection(false) }
                        } label: { Image(systemName: "checklist") }
                        .disabled(model.selection.isEmpty || model.busy).help("Include or exclude highlighted rows")
                    }.padding(.horizontal, 24).padding(.bottom, 15)
                    proposalTable
                }
                if let report = model.report, !report.issues.isEmpty {
                    DisclosureGroup("\(report.issues.count) scan notices") {
                        ScrollView { Text(report.issues.joined(separator: "\n")).font(.caption).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 100)
                    }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 24).padding(.vertical, 8)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(model.selectedCount) files included").font(.callout.weight(.medium))
                        Text("No overwrites. No deletions.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.prepareApply() } label: { Label("Review & organize", systemImage: "arrow.right") }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.canApply)
                }.padding(20)
            } else { emptyState }
        }
    }

    private var proposalTable: some View {
        Table(model.filteredProposals, selection: $model.selection) {
            TableColumn("Move") { row in
                Toggle("Include \(row.snapshot.name)", isOn: Binding(get: { row.included }, set: { model.updateProposal(row.id, included: $0) }))
                    .labelsHidden().toggleStyle(.checkbox).disabled(model.busy)
            }.width(40)
            TableColumn("File") { row in
                HStack(spacing: 10) {
                    Image(systemName: row.snapshot.fileExtension == "pdf" ? "doc.richtext" : "doc.text")
                        .foregroundStyle(Color.triageAccent).font(.system(size: 20)).frame(width: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.snapshot.name).font(.system(size: 12, weight: .medium))
                            .lineLimit(2).truncationMode(.middle)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(ByteCountFormatter.string(fromByteCount: row.snapshot.identity.size, countStyle: .file))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 7).help(row.snapshot.relativePath)
            }.width(min: 150, ideal: 220)
            TableColumn("Destination") { row in
                VStack(alignment: .leading, spacing: 5) {
                        Text(row.destination).font(.system(size: 11)).lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    if let issue = row.issue {
                        Label("Needs attention", systemImage: "exclamationmark.circle.fill").font(.caption2).foregroundStyle(.orange).help(issue)
                    } else {
                        Text(row.edited ? "Edited by you" : "Ready to move").font(.caption2).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 6)
            }.width(min: 140, ideal: 260)
        }
        .contextMenu {
            Button("Include highlighted rows") { model.includeSelection(true) }.disabled(model.busy)
            Button("Exclude highlighted rows") { model.includeSelection(false) }.disabled(model.busy)
            if let proposal = model.focusedProposal { Button("Quick Look") { model.showPreview(proposal) }.disabled(model.busy) }
        }
        .onKeyPress(.space) {
            guard !model.busy, let proposal = model.focusedProposal else { return .ignored }
            model.showPreview(proposal); return .handled
        }
    }

    private var emptyState: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 28).fill(Color.triageAccent.opacity(0.07)).frame(width: 160, height: 130).rotationEffect(.degrees(-7))
                Image(systemName: "tray.2.fill").font(.system(size: 65, weight: .light)).foregroundStyle(Color.triageAccent)
                Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.triageAccent).offset(x: 51, y: 37)
            }.accessibilityHidden(true)
            VStack(spacing: 10) {
                Text("Your files. Your call.").font(.title2.weight(.semibold))
                Text("Choose your source and destination, then scan.\nSee exactly where each file will go before anything moves.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4)
            }
            Button(action: model.makeSample) { Label("Try with sample files", systemImage: "sparkles") }
                .controlSize(.large).disabled(model.busy || model.startupIssue != nil)
            Text("20 disposable documents. A safe place to explore.").font(.caption).foregroundStyle(.tertiary)
            Spacer()
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle").foregroundStyle(Color.triageAccent)
                Text("Scans include subfolders. Hidden files, packages, links, network volumes, and undownloaded iCloud files are excluded. Only same-volume moves are supported.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(16).background(Color.triageAccent.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 30).padding(.bottom, 30)
        }.frame(maxWidth: .infinity)
    }
}

@MainActor
struct MetricCard: View {
    let value: String
    let title: String
    let symbol: String
    var warning = false
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(warning ? Color.orange : Color.triageAccent)
            VStack(alignment: .leading, spacing: 3) {
                Text(value).font(.system(size: 21, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.padding(14).frame(maxWidth: .infinity)
            .background(Color.triageSurface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.13)))
            .accessibilityElement(children: .combine)
    }
}

@MainActor
struct SearchField: View {
    @Binding var text: String
    let placeholder: String
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(placeholder, text: $text).textFieldStyle(.plain).accessibilityLabel(placeholder)
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Clear search") }
        }.padding(9).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
    }
}
