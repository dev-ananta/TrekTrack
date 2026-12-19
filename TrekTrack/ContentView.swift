import SwiftUI
import MapKit

struct ContentView: View {
    @AppStorage("trekTrackIsDarkMode") private var isDarkMode = false

    @State private var trekMap = TrekMapModel()
    @State private var journeyStore = JourneyStore()
    @State private var isMapExpanded = false
    @State private var selectedJourney: Journey?
    
    @Environment(\.scenePhase) private var scenePhase

    private var pageBackground: Color {
        isDarkMode
            ? Color(red: 0.07, green: 0.08, blue: 0.09)
            : Color(red: 0.96, green: 0.97, blue: 0.98)
    }

    private var cardBackground: Color {
        isDarkMode
            ? Color(red: 0.13, green: 0.14, blue: 0.16)
            : Color.white
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header

                VStack(alignment: .leading, spacing: 16) {
                    sectionHeading(
                        "Appearance",
                        subtitle: "Choose how TrekTrack looks."
                    )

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
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 14) {
                    sectionHeading(
                        "Explore map",
                        subtitle: "See where you are, plan a route and track your journey."
                    )

                    ZStack(alignment: .bottomTrailing) {
                        TrekMapView(model: trekMap)
                            .frame(height: 270)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                        Button {
                            isMapExpanded = true
                        } label: {
                            Label(
                                "Expand map",
                                systemImage: "arrow.up.left.and.arrow.down.right"
                            )
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(.regularMaterial, in: Capsule())
                        }
                        .padding(12)
                    }

                    MapCompanionPanel(model: trekMap, store: journeyStore)
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    Text("Tap the map to drop a destination, or expand it for a larger view.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    sectionHeading(
                        "Journey history",
                        subtitle: "Your recent and favorite walks and rides."
                    )

                    JourneyHistorySection(store: journeyStore, cardBackground: cardBackground) { journey in
                        selectedJourney = journey
                    }
                }

                VStack(alignment: .leading, spacing: 16) {
                    sectionHeading(
                        "Journey alerts",
                        subtitle: "Choose when TrekTrack checks in during a journey."
                    )

                    JourneyAlertsCard()
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(pageBackground.ignoresSafeArea())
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
            Button("OK", role: .cancel) {}
        } message: {
            Text(journeyStore.recoveryNotice ?? "")
        }
        .sheet(isPresented: $isMapExpanded) {
            ExpandedMapView(model: trekMap, store: journeyStore)
                .preferredColorScheme(isDarkMode ? .dark : .light)
                .frame(minWidth: 500, minHeight: 400)
        }
        .sheet(item: $selectedJourney) { journey in
            JourneyDetailView(journeyID: journey.id, store: journeyStore, model: trekMap)
                .preferredColorScheme(isDarkMode ? .dark : .light)
                .frame(minWidth: 500, minHeight: 560)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("TrekTrack")
                .font(.largeTitle.bold())

            Text("Make the experience yours.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title3.bold())

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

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

private struct ExpandedMapView: View {
    let model: TrekMapModel
    let store: JourneyStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Map")
                    .font(.headline)

                Spacer()

                Button("Done") {
                    dismiss()
                }
            }
            .padding()

            TrekMapView(model: model)
                // safeAreaInset keeps Apple's map controls and legal label visible above the panel
                .safeAreaInset(edge: .bottom) {
                    MapCompanionPanel(model: model, store: store)
                        .padding(16)
                        .frame(maxWidth: 520, alignment: .leading)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .padding(16)
                }
        }
    }
}

#Preview {
    ContentView()
}
