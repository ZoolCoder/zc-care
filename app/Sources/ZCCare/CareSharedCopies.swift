import SwiftUI
import ZCCareCore

extension Care {
    /// Finds files with the same bytes across node_modules folders and, once
    /// asked, turns each copy into an APFS clone of one of them. Both steps
    /// read every candidate file, so they run off the main actor, and the
    /// busy banner can cancel either.
    func shareDependencyCopies() async {
        guard store.busy == nil else { return }
        store.busy = "Looking for identical files in node_modules"
        defer { store.busy = nil }
        let roots = ProjectDependencies.roots(home: NSHomeDirectory())
        let (scan, stoppedLooking) = await offMain { CloneDedupe.scan(roots: roots) }
        guard !stoppedLooking else {
            store.message = Store.Message(text: "Stopped looking for identical files. Nothing was changed.", failed: false)
            return
        }
        guard !scan.groups.isEmpty else {
            store.message = Store.Message(text: "No identical files in node_modules left to share.", failed: false)
            return
        }
        guard Alerts.confirm("Share \(Store.counted(scan.copies, "identical file"))?",
                             "Up to \(Store.bytes(scan.saving)) can be freed. Each copy becomes an APFS clone of one of them: "
                                 + "projects read the same bytes, npm and lockfiles see no change, and an edit in one "
                                 + "project never reaches another. Files changed in the last 10 minutes stay as they are. "
                                 + "This can take several minutes.",
                             button: "Share") else { return }
        store.busy = "Sharing identical files in node_modules"
        let (report, stopped) = await offMain { CloneDedupe.share(scan, roots: roots) }
        // The saving is a most-it-can-be, not a measured one, so the log
        // records the run without bytes.
        if report.replaced > 0 { store.record(.developer, "Share identical files in node_modules") }
        store.message = Store.Message(text: summary(report, stopped: stopped), failed: !report.stranded.isEmpty)
        monitor.readDisk()
    }

    private func summary(_ report: CloneReport, stopped: Bool) -> String {
        var text = (stopped ? "Stopped. " : "") + "\(Store.counted(report.replaced, "file")) now share their blocks, "
            + "freeing up to \(Store.bytes(report.saved))."
        if report.kept > 0 {
            text += " \(Store.counted(report.kept, "file")) stayed as they were."
        }
        if !report.stranded.isEmpty {
            text += " \(Store.counted(report.stranded.count, "swap")) could not be undone; the file it took sits beside "
                + "it as .zccare-clone-…: " + report.stranded.map { ($0 as NSString).abbreviatingWithTildeInPath }.joined(separator: ", ")
        }
        return text
    }

    /// Runs work off the main actor so the busy banner's Cancel stops it,
    /// with whether it was cancelled. The work checks for cancellation
    /// itself and returns what it got done.
    private func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> (T, cancelled: Bool) {
        await store.cancellable {
            let task = Task.detached(priority: .userInitiated, operation: work)
            let value = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            return (value, Task.isCancelled)
        }
    }
}

/// The row that starts sharing identical node_modules files.
struct SharedCopiesSection: View {
    @Bindable var care: Care

    var body: some View {
        CareSection("Identical Files in node_modules") {
            CareRow(icon: SymbolTile(symbol: "doc.on.doc.fill", colors: Tint.green, size: 32),
                title: "Share identical dependency files",
                detail: "Projects often install the same packages. Each identical file can become an APFS clone of one copy, "
                    + "so it takes space once; projects and lockfiles stay as they are. Looking takes several minutes.",
                value: "") {
                Button("Share Copies…") { Task { await care.shareDependencyCopies() } }
                    .controlSize(.small)
                    .disabled(care.store.busy != nil)
            }
        }
    }
}
