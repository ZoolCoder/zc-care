import AppKit
import ZCCareCore

/// The questions the app asks before it changes the machine.
@MainActor
enum Alerts {
    /// Lists every change in the plan; deletions get a warning of their own.
    static func confirm(plan: PlanDoc) -> Bool {
        let alert = NSAlert()
        // What undo cannot take back comes first and marked, so the cut at 25 never hides it.
        let changes = plan.actions.filter { $0.manual != true }
            .sorted { ($0.op == "DELETE" || $0.destructive == true) && !($1.op == "DELETE" || $1.destructive == true) }
        alert.messageText = changes.count == 1 ? "Make this change?" : "Make these \(changes.count) changes?"
        let lines = changes.prefix(25).map { "\($0.destructive == true && $0.op != "DELETE" ? "⚠︎ " : "")\($0.op)  \($0.resource)" }
        var text = lines.joined(separator: "\n")
        if changes.count > lines.count { text += "\n… and \(changes.count - lines.count) more" }
        if plan.deletes {
            alert.alertStyle = .critical
            text = "This plan deletes things, overwrites edits made outside zc-care or runs scripts; undo cannot take that back.\n\n" + text
        }
        alert.informativeText = text
        alert.addButton(withTitle: plan.deletes ? "Apply Anyway" : "Apply")
        alert.addButton(withTitle: "Cancel")
        return run(alert) == .alertFirstButtonReturn
    }

    /// The first few items, one a line, and how many more there are, so a
    /// long list does not grow the alert past the screen.
    static func lines(_ items: [String], max: Int = 8) -> String {
        items.prefix(max).joined(separator: "\n") + (items.count > max ? "\nand \(items.count - max) more" : "")
    }

    static func confirm(fix command: String, for title: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Fix \(title)?"
        alert.informativeText = "This runs as administrator, after macOS asks for your password:\n\n\(command)"
        alert.addButton(withTitle: "Fix")
        alert.addButton(withTitle: "Cancel")
        return run(alert) == .alertFirstButtonReturn
    }

    static func confirmQuit(_ app: NSRunningApplication) -> Bool {
        guard app != .current, app.activationPolicy == .regular, !app.isTerminated else { return false }
        return confirm("Quit \(app.localizedName ?? "this app")?", "Save any work you want to keep before quitting.", button: "Quit")
    }

    static func confirm(_ title: String, _ text: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        return run(alert) == .alertFirstButtonReturn
    }

    /// Put Back without Full Disk Access: macOS keeps the Trash closed,
    /// so the way is the Finder's own Put Back, or granting access.
    static func trashClosed(_ items: [Trashed]) -> PutBackWay? {
        let alert = NSAlert()
        let names = items.prefix(3).map { ($0.inTrash as NSString).lastPathComponent }.joined(separator: "\n")
        let rest = items.count > 3 ? "\n+ \(items.count - 3) more" : ""
        alert.messageText = "Put back \(Store.counted(items.count, "item")) with Finder"
        alert.informativeText = "Choose File → Put Back in Finder to restore the selected items to their original locations. "
            + "ZC Care will update automatically.\n\n" + names + rest
            + "\n\nFor direct restore in ZC Care, allow Full Disk Access in Privacy Settings."
        alert.addButton(withTitle: "Show in Trash")
        alert.addButton(withTitle: "Open Privacy Settings")
        alert.addButton(withTitle: "Cancel")
        switch run(alert) {
        case .alertFirstButtonReturn: return .finder
        case .alertSecondButtonReturn: return .grant
        default: return nil
        }
    }

    enum PutBackWay { case finder, grant }

    static func info(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        _ = run(alert)
    }

    /// Actions from the menu bar can start while another app is frontmost.
    private static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate()
        return PanelWindow.present(alert)
    }
}
