import Combine
import SwiftUI

/// The four permanent destinations, in Design III order.
enum Destination: Hashable, CaseIterable {
    case today, journal, calendar, restoration
}

/// Shared navigation state, so one screen can send the player to another
/// (for example "2 of 12 leads found" opens Restoration).
@MainActor
@Observable
final class Navigator {
    var selection: Destination = .today
    /// The game day the Calendar should show when it next appears.
    var calendarFocusDay: Int?
    var showingSettings = false
    var showingProgress = false

    func showCalendar(at day: Int) {
        calendarFocusDay = day
        selection = .calendar
    }
}

/// Chooses the screen for the journey's phase: welcome, the main tabs, or a
/// notice when no content pack is installed.
struct RootView: View {
    @Environment(GameModel.self) private var game
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch game.phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).nightBackground()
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
            if phase == .active {
                game.refresh()
                game.scheduleMidnightRefresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            Log.info(.calendar, "day_changed")
            game.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            Log.info(.calendar, "time_zone_changed")
            game.refresh()
            game.scheduleMidnightRefresh()
        }
        .alert("Couldn't save", isPresented: Binding(get: { game.lastError != nil },
                                                    set: { if !$0 { game.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(game.lastError ?? "")
        }
    }
}

/// Bottom tabs on iPhone; an adaptive sidebar on iPad. Settings stays out of
/// the primary navigation and opens from the toolbar.
struct MainTabs: View {
    @State private var navigator = Navigator()

    var body: some View {
        @Bindable var navigator = navigator
        TabView(selection: $navigator.selection) {
            Tab("Today", systemImage: "sparkle", value: Destination.today) {
                NavigationStack { TodayView() }
            }
            Tab("Journal", systemImage: "book", value: Destination.journal) {
                NavigationStack { JournalView() }
            }
            Tab("Calendar", systemImage: "calendar", value: Destination.calendar) {
                NavigationStack { CalendarView() }
            }
            Tab("Restoration", systemImage: "diamond", value: Destination.restoration) {
                NavigationStack { RestorationView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .sheet(isPresented: $navigator.showingSettings) { SettingsView() }
        .sheet(isPresented: $navigator.showingProgress) { ProgressSheet() }
        .environment(navigator)
    }
}

/// Progress and Settings, in the toolbar of every primary screen.
struct ScreenToolbar: ToolbarContent {
    @Environment(Navigator.self) private var navigator

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { navigator.showingProgress = true } label: {
                Label("Progress", systemImage: "sparkle").labelStyle(.titleAndIcon)
            }
            .tint(Theme.gold)
            .accessibilityIdentifier("open_progress")
            Button { navigator.showingSettings = true } label: {
                Label("Settings", systemImage: "slider.horizontal.3")
            }
            .accessibilityIdentifier("open_settings")
        }
    }
}

/// The first screen before a journey begins.
struct WelcomeView: View {
    @Environment(GameModel.self) private var game
    private let build = BuildInfo.current

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.l) {
                    SceneArt(seasonIndex: 0)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.hero))
                    Text("The Chronicles of Everlight")
                        .font(Theme.display())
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
                        .font(Theme.journal(.title3))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.mist)
                    Button("Begin the journey") { game.startJourney() }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("begin_journey")
                        .padding(.top, Theme.Space.l)
                    Text("Day 1 is today. Each day ends at midnight where you are.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mist)
                        .multilineTextAlignment(.center)
                    Text("Version \(build.appVersion) (\(build.buildNumber)) · Krowsingre Publishing")
                        .font(.footnote)
                        .foregroundStyle(Theme.mist)
                    NavigationLink("Diagnostics") { DiagnosticsView() }
                        .accessibilityIdentifier("open_diagnostics")
                        .frame(minHeight: Theme.minimumTarget)
                }
                .padding(Theme.Space.xl)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .nightBackground()
        }
    }
}

struct ContentMissingView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.l) {
                Text("The story isn't installed").font(Theme.heading())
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
