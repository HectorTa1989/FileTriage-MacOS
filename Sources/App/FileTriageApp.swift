import SwiftUI

@main
@MainActor
struct FileTriageApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("FileTriage", id: "main") {
            WorkspaceView(model: model, pro: model.pro)
                .frame(minWidth: 1080, minHeight: 680)
                .tint(.triageAccent)
        }
        .defaultSize(width: 1380, height: 860)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("FileTriage Pro…") { model.showPro = true }.disabled(!model.canShowPro || model.showPro)
            }
            CommandGroup(replacing: .newItem) {
                Button("Choose Source Folder…") { model.chooseFolder(source: true) }
                    .keyboardShortcut("o").disabled(model.busy)
                Button("Choose Destination Folder…") { model.chooseFolder(source: false) }
                    .keyboardShortcut("o", modifiers: [.command, .shift]).disabled(model.busy)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Review Recovery…") { model.prepareRecovery() }
                    .keyboardShortcut("z").disabled(model.busy || model.historySelection.isEmpty || model.page != .history)
            }
            CommandMenu("Organize") {
                Button("Scan Folder") { model.scan() }.keyboardShortcut("r").disabled(!model.canScan)
                Button("Review Selected Moves…") { model.prepareApply() }.keyboardShortcut(.return, modifiers: [.command]).disabled(!model.canApply)
                Divider()
                Button("Export CSV…") { model.exportCSV() }
                    .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(!model.canExportCSV)
                Button("Try Sample Folder") { model.makeSample() }.disabled(model.busy)
                Divider()
                Button("Cancel Current TriageOperation") { model.cancel() }.keyboardShortcut(".").disabled(!model.busy)
            }
        }
    }
}

extension Color {
    static let triageAccent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.40, green: 0.83, blue: 0.68, alpha: 1)
            : NSColor(red: 0.12, green: 0.43, blue: 0.34, alpha: 1)
    })
    static let triageSurface = Color(nsColor: .controlBackgroundColor)
}
