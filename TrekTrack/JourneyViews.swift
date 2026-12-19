//
//  JourneyViews.swift
//  TrekTrack
//
//  Created by Anant Parikh on 12/17/26.
//

import SwiftUI
import MapKit

// MARK: - Stat tiles

struct JourneyStat: Identifiable {
    let title: String
    let value: String
    var caption: String? = nil
    var id: String { title }
}

struct JourneyStatsGrid: View {
    let stats: [JourneyStat]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
            ForEach(stats) { stat in
                VStack(alignment: .leading, spacing: 3) {
                    Text(stat.title.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Text(stat.value)
                        .font(.trekDisplay(20))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    if let caption = stat.caption {
                        Text(caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(TrekTheme.Spacing.row)
                .background(TrekTheme.tileBackground,
                            in: RoundedRectangle(cornerRadius: TrekTheme.Radius.tile, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

@MainActor extension Journey {
    var stats: [JourneyStat] {
        var result = [
            JourneyStat(title: "Distance", value: JourneyFormat.distance(distanceMeters)),
            JourneyStat(title: "Time", value: JourneyFormat.duration(duration)),
            JourneyStat(
                title: "Pace",
                value: JourneyFormat.pace(distanceMeters: distanceMeters, seconds: duration),
                caption: mode == .cycling ? JourneyFormat.speed(distanceMeters: distanceMeters, seconds: duration) : nil
            ),
            JourneyStat(
                title: "Elevation gain",
                value: JourneyFormat.elevation(elevationGainMeters),
                caption: "\(JourneyFormat.elevation(elevationLossMeters)) descent"
            )
        ]
        if let high = highestAltitude, let low = lowestAltitude {
            result.append(JourneyStat(
                title: "Highest point",
                value: JourneyFormat.elevation(high),
                caption: "Lowest \(JourneyFormat.elevation(low))"
            ))
        }
        return result
    }
}

// MARK: - Live journey panel

struct ActiveJourneyPanel: View {
    @State private var isConfirmingDiscard = false

    let model: TrekMapModel
    let store: JourneyStore

    var body: some View {
        if let journey = model.tracker.active {
            VStack(alignment: .leading, spacing: TrekTheme.Spacing.block) {
                HStack {
                    Label("\(journey.mode.journeyNoun) in progress", systemImage: journey.mode.systemImage)
                        .font(.headline)
                        .foregroundStyle(journey.mode.color)

                    Spacer(minLength: 8)

                    if journey.hasArrived {
                        Label("Arrived", systemImage: "flag.checkered")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TrekTheme.destination)
                    }
                }

                if journey.isWaitingForAccurateFix {
                    Label("Weak GPS signal. Distance resumes once your position is accurate.", systemImage: "location.slash")
                        .font(.footnote)
                        .foregroundStyle(TrekTheme.warning)
                }

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    JourneyStatsGrid(stats: liveStats(for: journey, at: context.date))
                }

                HStack(spacing: 10) {
                    Button(role: .destructive) {
                        isConfirmingDiscard = true
                    } label: {
                        Text("Discard").frame(maxWidth: .infinity)
                    }
                    .trekSecondaryButton()

                    Button {
                        if let finished = model.finishJourney() {
                            withAnimation { store.add(finished) }
                        }
                    } label: {
                        Text("Finish").frame(maxWidth: .infinity)
                    }
                    .trekPrimaryButton(tint: journey.mode.color)
                }
            }
            .confirmationDialog("Discard this journey?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { model.discardJourney() }
            } message: {
                Text("It won't be saved to your history.")
            }
        }
    }

    private func liveStats(for journey: JourneyTracker.Active, at date: Date) -> [JourneyStat] {
        let elapsed = date.timeIntervalSince(journey.startDate)

        var stats = [
            JourneyStat(title: "Distance", value: JourneyFormat.distance(journey.distanceMeters)),
            JourneyStat(title: "Time", value: JourneyFormat.duration(elapsed)),
            JourneyStat(
                title: "Pace",
                value: JourneyFormat.pace(distanceMeters: journey.distanceMeters, seconds: elapsed),
                caption: journey.mode == .cycling
                    ? JourneyFormat.speed(distanceMeters: journey.distanceMeters, seconds: elapsed)
                    : nil
            ),
            JourneyStat(
                title: "Elevation",
                value: journey.currentAltitude.map { JourneyFormat.elevation($0) } ?? "—",
                caption: "+\(JourneyFormat.elevation(journey.elevationGainMeters)) climbed"
            )
        ]

        if let left = journey.timeRemaining(now: date) {
            stats.append(JourneyStat(
                title: "Time left",
                value: journey.hasArrived ? "Arrived" : "~\(JourneyFormat.timeLeft(left))",
                caption: journey.remainingMeters.map { "\(JourneyFormat.distance($0)) to go" }
            ))
        }
        return stats
    }
}

// MARK: - History

struct JourneyHistorySection: View {
    let store: JourneyStore

    var body: some View {
        VStack(alignment: .leading, spacing: TrekTheme.Spacing.section) {
            if store.journeys.isEmpty && store.isLoading {
                ProgressView("Loading your journeys…")
                    .frame(maxWidth: .infinity)
                    .trekCard()
            } else if store.journeys.isEmpty {
                ContentUnavailableView {
                    Label("No journeys yet", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text("Finish a walk or ride and it'll show up here.")
                } actions: {
                    Button("Plan a journey", systemImage: "map") {
                        AppNavigation.shared.showMap()
                    }
                    .trekPrimaryButton()
                }
                .trekCard()
            } else {
                if !store.favorites.isEmpty {
                    journeyGroup(title: "Favorites", systemImage: "star.fill", journeys: store.favorites)
                }
                if !store.recents.isEmpty {
                    journeyGroup(title: "Recent", systemImage: "clock", journeys: store.recents)
                }
                Text("TrekTrack keeps your last \(JourneyStore.recentLimit) journeys on this device only. Star one to keep it for good.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func journeyGroup(title: String, systemImage: String, journeys: [Journey]) -> some View {
        VStack(alignment: .leading, spacing: TrekTheme.Spacing.row) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            ForEach(journeys) { journey in
                if journey.id != journeys.first?.id {
                    Divider()
                }
                JourneyRow(
                    journey: journey,
                    onToggleFavorite: { withAnimation { store.toggleFavorite(journey.id) } },
                    onDelete: { withAnimation { store.delete(journey.id) } }
                )
            }
        }
        .trekCard()
    }
}

private struct JourneyRow: View {
    let journey: Journey
    let onToggleFavorite: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: TrekTheme.Spacing.row) {
            NavigationLink(value: journey.id) {
                HStack(spacing: TrekTheme.Spacing.row) {
                    ModeBadge(mode: journey.mode)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(journey.startDate.formatted(date: .abbreviated, time: .shortened))
                            .font(.subheadline.weight(.semibold))

                        Text("\(JourneyFormat.distance(journey.distanceMeters)) · \(JourneyFormat.duration(journey.duration)) · \(JourneyFormat.pace(distanceMeters: journey.distanceMeters, seconds: journey.duration))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(journey.mode.journeyNoun) on \(journey.startDate.formatted(date: .abbreviated, time: .shortened))")
            .accessibilityHint("Shows journey details.")

            Button(action: onToggleFavorite) {
                Image(systemName: journey.isFavorite ? "star.fill" : "star")
                    .font(.title3)
                    .foregroundStyle(journey.isFavorite ? TrekTheme.favorite : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(journey.isFavorite ? "Remove from favorites" : "Add to favorites")
        }
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}

// MARK: - Journey detail (pushed from History)

struct JourneyDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingDelete = false

    let journeyID: Journey.ID
    let store: JourneyStore
    let model: TrekMapModel

    var body: some View {
        Group {
            if let journey = store.journey(id: journeyID) {
                content(for: journey)
            } else {
                ContentUnavailableView("Journey removed", systemImage: "trash")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .trekScreenBackground()
            }
        }
        .navigationTitle("Journey details")
        .toolbarTitleDisplayMode(.inline)
    }

    private func content(for journey: Journey) -> some View {
        TrekScreen {
            HStack(spacing: TrekTheme.Spacing.row) {
                ModeBadge(mode: journey.mode)

                VStack(alignment: .leading, spacing: 2) {
                    Text(journey.mode.journeyNoun)
                        .font(.trekDisplay(26, relativeTo: .title2))
                        .accessibilityAddTraits(.isHeader)

                    Text(journey.startDate.formatted(date: .complete, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Map(initialPosition: .automatic) {
                if journey.points.count > 1 {
                    MapPolyline(coordinates: journey.coordinates)
                        .stroke(journey.mode.color, lineWidth: 5)
                }
                if let start = journey.points.first {
                    Marker("Start", systemImage: journey.mode.systemImage, coordinate: start.coordinate)
                        .tint(journey.mode.color)
                }
                if let end = journey.points.last, journey.points.count > 1 {
                    Marker("Finish", systemImage: "flag.checkered", coordinate: end.coordinate)
                        .tint(TrekTheme.destination)
                }
            }
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: TrekTheme.Radius.card, style: .continuous))

            JourneyStatsGrid(stats: journey.stats)

            VStack(spacing: TrekTheme.Spacing.row) {
                if let end = journey.points.last {
                    Button {
                        model.setDestination(end.coordinate)
                        AppNavigation.shared.showMap()
                    } label: {
                        Label("Plan a route back here", systemImage: "arrow.triangle.turn.up.right.diamond")
                            .frame(maxWidth: .infinity)
                    }
                    .trekPrimaryButton()
                    .disabled(model.tracker.isActive)
                }

                Button {
                    withAnimation { store.toggleFavorite(journey.id) }
                } label: {
                    Label(journey.isFavorite ? "Remove from favorites" : "Add to favorites",
                          systemImage: journey.isFavorite ? "star.slash" : "star")
                        .frame(maxWidth: .infinity)
                }
                .trekSecondaryButton(tint: TrekTheme.favorite)

                Button(role: .destructive) {
                    isConfirmingDelete = true
                } label: {
                    Label("Delete journey", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .trekSecondaryButton()
            }
            .confirmationDialog("Delete this journey?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(journey.id)
                    dismiss()
                }
            } message: {
                Text("This can't be undone.")
            }
        }
    }
}

// MARK: - Alerts setting

struct JourneyAlertsCard: View {
    @Bindable private var preferences = UserPreferences.shared

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Distance alerts")
                    .font(.headline)

                Text("Get a notification at each benchmark with your time, pace and time left.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Picker("Distance alerts", selection: $preferences.alertInterval) {
                Text("Off").tag(0.0)
                Text("Every ½ \(preferences.units.shortName)").tag(0.5)
                Text("Every 1 \(preferences.units.shortName)").tag(1.0)
                Text("Every 2 \(preferences.units.shortName)").tag(2.0)
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
    }
}
