import AppKit
import SwiftUI
import ZCCareCore

// MARK: Cloud Cleanup

struct CloudCleanupView: View {
    @Bindable var care: Care

    var body: some View {
        let scans = care.cloud ?? []
        VStack(spacing: 0) {
            CareHeader(module: .cloud, subtitle: subtitle(scans), busy: care.scanningCloud || care.store.busy != nil,
                   action: ("Rescan", { Task { await care.scanCloud() } }))
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if scans.isEmpty, care.scanningCloud {
                        CareSection("Looking through your cloud folders") {
                            Text("macOS may ask to let ZC Care read the files iCloud Drive and other providers keep. Only sizes are read.")
                                .foregroundStyle(.secondary).padding(10)
                        }
                    }
                    if scans.isEmpty, !care.scanningCloud {
                        CareSection("No cloud folders") {
                            Text("iCloud Drive, Google Drive, OneDrive and Dropbox show here once they sync to this Mac.")
                                .foregroundStyle(.secondary).padding(10)
                        }
                    }
                    ForEach(scans) { scan in
                        CareSection("\(scan.drive.name) · \(Store.bytes(scan.downloaded)) downloaded") {
                            if scan.files.isEmpty {
                                Text("No downloaded file over \(Store.bytes(Care.cloudFile)).").foregroundStyle(.secondary).padding(10)
                            }
                            ForEach(scan.files) { file in
                                CareRow(icon: Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().frame(width: 32, height: 32),
                                    title: file.name, detail: folder(file, in: scan.drive) + (file.modified.map { " · modified " + relativeDate($0) } ?? ""),
                                    value: Store.bytes(file.size)) {
                                    Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                                        Image(systemName: "magnifyingglass").accessibilityLabel("Show in Finder")
                                    }
                                    .controlSize(.small)
                                    .help("Show in Finder")
                                    Button("Remove Download") { Task { await care.removeDownload(file, from: scan.drive) } }
                                        .controlSize(.small)
                                        .disabled(care.store.busy != nil)
                                }
                                .contextMenu { IgnoreMenu(store: care.store, url: file.url) }
                            }
                        }
                    }
                    if !scans.isEmpty {
                        Text("Remove Download frees the space a file takes on this Mac. The file stays in the cloud and downloads again when you open it.")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 70)
            }
        }
    }

    private func subtitle(_ scans: [Care.CloudScan]) -> String {
        if care.scanningCloud { return "Looking through your cloud folders…" }
        let total = scans.reduce(0) { $0 + $1.downloaded }
        return total > 0 ? "\(Store.bytes(total)) of cloud files are downloaded to this Mac" : "Nothing from the cloud takes space here"
    }

    private func folder(_ file: LargeFile, in drive: CloudDrive) -> String {
        let parent = file.url.deletingLastPathComponent().path
        let inside = parent.dropFirst(drive.url.path.count)
        return drive.name + (inside.isEmpty ? "" : String(inside))
    }
}
