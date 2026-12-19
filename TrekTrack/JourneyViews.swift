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
                        .font(.title3.weight(.semibold))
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
                .padding(12)
                .background(Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

extension Journey {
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
    let model: TrekMapModel
    let store: JourneyStore
    @State private var isConfirmingDiscard = false

    var body: some View {
        if let journey = model.tracker.active {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("\(journey.mode.journeyNoun) in progress", systemImage: journey.mode.systemImage)
                        .font(.headline)
                        .foregroundStyle(journey.mode.color)

                    Spacer(minLength: 8)

                    if journey.hasArrived {
                        Label("Arrived", systemImage: "flag.checkered")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                }

                if journey.isWaitingForAccurateFix {
                    Label("Weak GPS signal. Distance resumes once your position is accurate.", systemImage: "location.slash")
                        .font(.footnote)
                        .foregroundStyle(.orange)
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
                    .buttonStyle(.bordered)

                    Button {
                        if let finished = model.finishJourney() {
                            withAnimation { store.add(finished) }
                        }
                    } label: {
                        Text("Finish").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(journey.mode.color)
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
    let cardBackground: Color
    let onSelect: (Journey) -> Void
    
    @State private var isConfirmingDeleteAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if store.journeys.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.title2)
                        .foregroundStyle(.secondary)

                    Text("Finish a walk or ride and it'll show up here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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

                Button("Delete all journey history", systemImage: "trash", role: .destructive) {
                    isConfirmingDeleteAll = true
                }
                .font(.footnote.weight(.semibold))
                .confirmationDialog("Delete all journey history?", isPresented: $isConfirmingDeleteAll, titleVisibility: .visible) {
                    Button("Delete all", role: .destructive) {
                        withAnimation { store.deleteAll() }
                    }
                } message: {
                    Text("Every saved walk and ride, including favorites and their routes, will be removed from this device. This can't be undone.")
                }
            }
        }
    }

    private func journeyGroup(title: String, systemImage: String, journeys: [Journey]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline)

            ForEach(journeys) { journey in
                if journey.id != journeys.first?.id {
                    Divider()
                }
                JourneyRow(
                    journey: journey,
                    onSelect: { onSelect(journey) },
                    onToggleFavorite: { withAnimation { store.toggleFavorite(journey.id) } },
                    onDelete: { withAnimation { store.delete(journey.id) } }
                )
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct JourneyRow: View {
    let journey: Journey
    let onSelect: () -> Void
    let onToggleFavorite: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onSelect) {
                HStack(spacing: 12) {
                    Image(systemName: journey.mode.systemImage)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(journey.mode.color, in: Circle())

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
                    .foregroundStyle(journey.isFavorite ? Color.yellow : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(journey.isFavorite ? "Remove from favorites" : "Add to favorites")
        }
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}

// MARK: - Journey detail

struct JourneyDetailView: View {
    let journeyID: Journey.ID
    let store: JourneyStore
    let model: TrekMapModel

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingDelete = false

    var body: some View {
        NavigationStack {
            Group {
                if let journey = store.journey(id: journeyID) {
                    content(for: journey)
                } else {
                    ContentUnavailableView("Journey removed", systemImage: "trash")
                }
            }
            .navigationTitle("Journey")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func content(for journey: Journey) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(journey.mode.journeyNoun, systemImage: journey.mode.systemImage)
                        .font(.title2.bold())
                        .foregroundStyle(journey.mode.color)

                    Text(journey.startDate.formatted(date: .complete, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Map(initialPosition: .automatic) {
                    if journey.points.count > 1 {
                        MapPolyline(coordinates: journey.coordinates)
                            .stroke(journey.mode.color, lineWidth: 5)
                    }
                    if let start = journey.points.first {
                        Marker("Start", systemImage: journey.mode.systemImage, coordinate: start.coordinate)
                            .tint(.green)
                    }
                    if let end = journey.points.last, journey.points.count > 1 {
                        Marker("Finish", systemImage: "flag.checkered", coordinate: end.coordinate)
                            .tint(.red)
                    }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                JourneyStatsGrid(stats: journey.stats)

                Button {
                    withAnimation { store.toggleFavorite(journey.id) }
                } label: {
                    Label(journey.isFavorite ? "Remove from favorites" : "Add to favorites",
                          systemImage: journey.isFavorite ? "star.slash" : "star")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.yellow)

                if let end = journey.points.last {
                    Button {
                        model.setDestination(end.coordinate)
                        dismiss()
                    } label: {
                        Label("Plan a route back here", systemImage: "arrow.triangle.turn.up.right.diamond")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.tracker.isActive)
                }

                Button(role: .destructive) {
                    isConfirmingDelete = true
                } label: {
                    Label("Delete journey", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .confirmationDialog("Delete this journey?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        store.delete(journey.id)
                        dismiss()
                    }
                } message: {
                    Text("This can't be undone.")
                }
            }
            .padding(20)
        }
    }
}

// MARK: - Alerts setting

struct JourneyAlertsCard: View {
    @AppStorage(JourneySettings.benchmarkKey) private var benchmarkMiles = JourneySettings.defaultBenchmarkMiles

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Mileage alerts")
                    .font(.headline)

                Text("Get a notification at each benchmark with your time, pace and time left.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Picker("Mileage alerts", selection: $benchmarkMiles) {
                Text("Off").tag(0.0)
                Text("Every ½ mi").tag(0.5)
                Text("Every mile").tag(1.0)
                Text("Every 2 mi").tag(2.0)
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
    }
}
