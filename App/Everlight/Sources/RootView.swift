import SwiftUI

/// Phase 0 home screen: the app's name, the Beta badge where it applies, and a
/// way to open Diagnostics. Real screens arrive as shells in Phase 1.
struct RootView: View {
    private let build = BuildInfo.current

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Spacer()
                Text("The Chronicles of Everlight")
                    .font(.title)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("app_title")
                if build.configuration.showsBetaBadge {
                    Text("Beta")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().strokeBorder())
                        .accessibilityIdentifier("beta_badge")
                }
                Text("Version \(build.appVersion) (\(build.buildNumber))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                NavigationLink("Diagnostics") { DiagnosticsView() }
                    .accessibilityIdentifier("open_diagnostics")
                    .padding(.bottom, 24)
            }
            .padding()
        }
    }
}
