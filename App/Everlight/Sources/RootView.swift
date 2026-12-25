import Combine
import SwiftUI

/// Chooses the screen for the journey's phase: welcome, the main tabs, or a
/// notice when no content pack is installed.
struct RootView: View {
    @Environment(GameModel.self) private var game
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch game.phase {
            case .loading:
                ProgressView().nightBackground()
            case .contentMissing:
                ContentMissingView()
            case .notStarted:
                WelcomeView()
            case .playing:
                MainTabs()
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { game.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            Log.info(.calendar, "day_changed")
            game.refresh()
        }
        .alert("Couldn't save", isPresented: Binding(get: { game.lastError != nil },
                                                    set: { if !$0 { game.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(game.lastError ?? "")
        }
    }
}

struct MainTabs: View {
    var body: some View {
        TabView {
            Tab("Tonight", systemImage: "moon.stars") { NavigationStack { TodayView() } }
            Tab("Journal", systemImage: "book.closed") { NavigationStack { JournalView() } }
            Tab("Calendar", systemImage: "calendar") { NavigationStack { CalendarView() } }
            Tab("Settings", systemImage: "gearshape") { NavigationStack { SettingsView() } }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

/// The first screen before a journey begins.
struct WelcomeView: View {
    @Environment(GameModel.self) private var game
    private let build = BuildInfo.current

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "light.beacon.max")
                    .font(.system(size: 56))
                    .foregroundStyle(Theme.gold)
                    .accessibilityHidden(true)
                Text("The Chronicles of Everlight")
                    .font(Theme.heading(.largeTitle))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("app_title")
                if build.configuration.showsBetaBadge {
                    Text("Beta")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().strokeBorder(Theme.gold))
                        .accessibilityIdentifier("beta_badge")
                }
                Text("A year of nights. One card each evening, and your journal of the road.")
                    .font(Theme.journal())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.mist)
                    .padding(.horizontal)
                Spacer()
                Button("Begin the journey") { game.startJourney() }
                    .buttonStyle(GoldButtonStyle())
                    .accessibilityIdentifier("begin_journey")
                    .padding(.horizontal, 32)
                Text("Day 1 is today. Each day ends at midnight where you are.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mist)
                Text("Version \(build.appVersion) (\(build.buildNumber))")
                    .font(.footnote)
                    .foregroundStyle(Theme.mist)
                NavigationLink("Diagnostics") { DiagnosticsView() }
                    .accessibilityIdentifier("open_diagnostics")
                    .padding(.bottom, 24)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nightBackground()
        }
    }
}

struct ContentMissingView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("The story isn't installed")
                    .font(Theme.heading())
                Text("This build has no content pack. Install a build that includes one.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.mist)
                NavigationLink("Diagnostics") { DiagnosticsView() }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nightBackground()
        }
    }
}
