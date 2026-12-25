import SwiftUI

/// Shows the startup diagnostics, and lets the player preview the full
/// diagnostic report before choosing to share it (plan §5.4).
struct DiagnosticsView: View {
    @Environment(AppModel.self) private var model
    @State private var previewText: String?
    @State private var loadingPreview = false

    var body: some View {
        List {
            Section {
                if let report = model.diagnostics {
                    ForEach(report.entries) { entry in
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.key).font(.footnote.monospaced())
                            Spacer()
                            Text(entry.value.description)
                                .font(.footnote.monospaced())
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } else {
                    ProgressView("Running diagnostics…")
                }
            } header: {
                Text("Startup diagnostics")
                    .accessibilityIdentifier("startup_diagnostics_header")
            }
            Section {
                Button(loadingPreview ? "Preparing report…" : "Preview diagnostic report") {
                    guard let report = model.diagnostics else { return }
                    loadingPreview = true
                    Task {
                        // Reading the log store can take seconds; keep it off the main thread.
                        let lines = await Task.detached(priority: .userInitiated) {
                            DiagnosticsExport.recentLogLines()
                        }.value
                        previewText = DiagnosticsExport.makeText(report: report, logLines: lines, generatedAt: Date())
                        loadingPreview = false
                        Log.info(.ui, "diagnostic_report_previewed")
                    }
                }
                .disabled(model.diagnostics == nil || loadingPreview)
                .accessibilityIdentifier("preview_report")
            } footer: {
                Text("The report contains only app and device details and the app's own log. It never contains your journal.")
            }
        }
        .navigationTitle("Diagnostics")
        .sheet(item: Binding(
            get: { previewText.map(PreviewText.init) },
            set: { previewText = $0?.text }
        )) { preview in
            NavigationStack {
                ScrollView {
                    Text(preview.text)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("Report preview")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { previewText = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        ShareLink(item: preview.text) { Text("Share") }
                            .accessibilityIdentifier("share_report")
                    }
                }
            }
        }
    }
}

/// Wraps the preview text so the sheet can be driven by an optional item.
private struct PreviewText: Identifiable {
    let text: String
    var id: Int { text.hashValue }
}
