import SwiftUI
import MapKit

// MARK: - Navigation

enum AppTab: Hashable {
    case map, history, settings
}

/// App-wide navigation state, so any screen (or a notification tap) can switch tabs.
@MainActor
@Observable
final class AppNavigation {
    static let shared = AppNavigation()

    var selectedTab: AppTab = .map
    var historyPath: [Journey.ID] = []

    func showMap() {
        selectedTab = .map
    }
}

// MARK: - Root

struct ContentView: View {
    @AppStorage("trekTrackIsDarkMode") private var isDarkMode = false

    @State private var trekMap = TrekMapModel()
    @State private var journeyStore = JourneyStore()
    @State private var navigation = AppNavigation.shared

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $navigation.selectedTab) {
            Tab("Map", systemImage: "map", value: AppTab.map) {
                MapScreen(model: trekMap, store: journeyStore)
            }
            .badge(trekMap.tracker.isActive ? Text("Live") : nil)

            Tab("History", systemImage: "clock.arrow.circlepath", value: AppTab.history) {
                HistoryScreen(store: journeyStore, model: trekMap, navigation: navigation)
            }

            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsScreen(isDarkMode: $isDarkMode, store: journeyStore)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(TrekTheme.accent)
        .preferredColorScheme(isDarkMode ? .dark : .light)
        .task {
            trekMap.startLocationUpdates()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                trekMap.startLocationUpdates()
                journeyStore.refresh()
            case .background:
                trekMap.pauseLocationUpdatesIfIdle()
            default:
                break
            }
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { journeyStore.lastError != nil },
                set: { if !$0 { journeyStore.lastError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(journeyStore.lastError ?? "")
        }
        .alert(
            "Journey recovered",
            isPresented: Binding(
                get: { journeyStore.recoveryNotice != nil },
                set: { if !$0 { journeyStore.recoveryNotice = nil } }
            )
        ) {
            Button("View history") {
                navigation.selectedTab = .history
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(journeyStore.recoveryNotice ?? "")
        }
    }
}

// MARK: - Map tab

private struct MapScreen: View {
    let model: TrekMapModel
    let store: JourneyStore

    var body: some View {
        NavigationStack {
            TrekMapView(model: model)
                // safeAreaInset keeps Apple's map controls and legal label visible above the panel
                .safeAreaInset(edge: .bottom) {
                    MapCompanionPanel(model: model, store: store)
                        .padding(TrekTheme.Spacing.card)
                        .frame(maxWidth: 520, alignment: .leading)
                        .background(
                            .regularMaterial,
                            in: RoundedRectangle(cornerRadius: TrekTheme.Radius.card, style: .continuous)
                        )
                        .padding(16)
                }
                .navigationTitle("Map")
                .toolbarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - History tab

private struct HistoryScreen: View {
    let store: JourneyStore
    let model: TrekMapModel
    @Bindable var navigation: AppNavigation

    var body: some View {
        NavigationStack(path: $navigation.historyPath) {
            TrekScreen {
                JourneyHistorySection(store: store)
            }
            .navigationTitle("History")
            .navigationDestination(for: Journey.ID.self) { id in
                JourneyDetailView(journeyID: id, store: store, model: model)
            }
        }
    }
}

// MARK: - Settings tab

private struct SettingsScreen: View {
    @Binding var isDarkMode: Bool
    let store: JourneyStore

    @State private var isConfirmingDeleteAll = false

    var body: some View {
        NavigationStack {
            TrekScreen {
                TrekSection("Appearance", subtitle: "Choose how TrekTrack looks.") {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(isDarkMode ? "Dark mode" : "Light mode")
                                .font(.headline)

                            Text("Switch between light and dark themes.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        ThemeSwitch(isOn: $isDarkMode)
                    }
                    .trekCard()
                }

                TrekSection("Journey alerts", subtitle: "Choose when TrekTrack checks in during a journey.") {
                    JourneyAlertsCard()
                        .trekCard()
                }

                TrekSection("Privacy", subtitle: "Your journeys and routes stay on this device.") {
                    VStack(alignment: .leading, spacing: TrekTheme.Spacing.row) {
                        Label("TrekTrack uses your location only while it's open, or while a journey is recording.",
                              systemImage: "location")

                        Label(SecureStorage.excludeFromBackup
                                ? "Journey history is encrypted when your device is locked and isn't included in backups."
                                : "Journey history is encrypted when your device is locked.",
                              systemImage: "lock")

                        Button("Delete all journey history", systemImage: "trash", role: .destructive) {
                            isConfirmingDeleteAll = true
                        }
                        .trekSecondaryButton()
                        .disabled(store.journeys.isEmpty)
                    }
                    .font(.subheadline)
                    .trekCard()
                    .confirmationDialog("Delete all journey history?", isPresented: $isConfirmingDeleteAll, titleVisibility: .visible) {
                        Button("Delete all", role: .destructive) {
                            withAnimation { store.deleteAll() }
                        }
                    } message: {
                        Text("Every saved walk and ride, including favorites and their routes, will be removed from this device. This can't be undone.")
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

// MARK: - Theme switch

private struct ThemeSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                isOn.toggle()
            }
        } label: {
            ZStack {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: isOn
                                ? [
                                    Color(red: 0.11, green: 0.12, blue: 0.20),
                                    Color(red: 0.08, green: 0.09, blue: 0.15)
                                ]
                                : [
                                    Color(red: 0.24, green: 0.49, blue: 0.68),
                                    Color(red: 0.36, green: 0.66, blue: 0.82)
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                HStack {
                    if isOn {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkle")
                            Image(systemName: "star.fill")
                                .font(.system(size: 7))
                            Image(systemName: "sparkle")
                                .font(.system(size: 9))
                        }
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.leading, 12)

                        Spacer(minLength: 0)
                    } else {
                        Image(systemName: "cloud.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(.white.opacity(0.95))
                            .padding(.leading, 11)

                        Spacer(minLength: 0)
                    }
                }

                HStack {
                    if isOn {
                        Spacer(minLength: 0)
                    }

                    ZStack {
                        Circle()
                            .fill(
                                isOn
                                    ? Color(red: 0.77, green: 0.80, blue: 0.85)
                                    : Color(red: 0.98, green: 0.79, blue: 0.20)
                            )
                            .frame(width: 34, height: 34)
                            .shadow(color: .black.opacity(0.22), radius: 3, x: 1, y: 2)

                        Image(systemName: isOn ? "moon.fill" : "sun.max.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(
                                isOn
                                    ? Color(red: 0.31, green: 0.35, blue: 0.43)
                                    : Color(red: 0.91, green: 0.59, blue: 0.08)
                            )
                    }

                    if !isOn {
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 5)
            }
            .frame(width: 76, height: 42)
            .clipShape(Capsule())
            .overlay {
                Capsule()
                    .stroke(.white.opacity(0.18), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Appearance")
        .accessibilityValue(isOn ? "Dark mode" : "Light mode")
        .accessibilityHint("Activate to switch themes.")
    }
}

#Preview {
    ContentView()
}
