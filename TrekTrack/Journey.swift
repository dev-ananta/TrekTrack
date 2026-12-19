//
//  Journey.swift
//  TrekTrack
//
//  Created by Anant Parikh on 12/17/26.
//

import Foundation
import CoreLocation
import os

// MARK: - Travel mode extras

extension TravelMode {
    var journeyNoun: String { self == .walking ? "Walk" : "Ride" }
    var startTitle: String { self == .walking ? "Start walk" : "Start ride" }
}

// MARK: - Saved data
// `nonisolated` lets these be read and written off the main thread.

/// One recorded GPS sample.
nonisolated struct JourneyPoint: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var altitude: Double?
    var timestamp: Date

    init(_ location: CLLocation) {
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        altitude = location.verticalAccuracy > 0 ? location.altitude : nil
        timestamp = location.timestamp
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// A finished walk or ride.
nonisolated struct Journey: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var mode: TravelMode
    var startDate: Date
    var endDate: Date
    var distanceMeters: Double
    var elevationGainMeters: Double
    var elevationLossMeters: Double
    var points: [JourneyPoint]
    var isFavorite = false

    var duration: TimeInterval { endDate.timeIntervalSince(startDate) }
    var coordinates: [CLLocationCoordinate2D] { points.map(\.coordinate) }
    var lowestAltitude: Double? { points.compactMap(\.altitude).min() }
    var highestAltitude: Double? { points.compactMap(\.altitude).max() }
}

// MARK: - Loading results

nonisolated enum HistoryLoadOutcome: Sendable {
    case loaded([Journey])
    case damaged
    case unavailable(String)
}

nonisolated struct HistorySnapshot: Sendable {
    var outcome: HistoryLoadOutcome
    var draft: Journey?
}

// MARK: - History store

/// Keeps every favorite plus the 5 most recent non-favorite journeys.
/// Loads and saves in the background so the app opens and responds instantly.
@MainActor
@Observable
final class JourneyStore {
    static let recentLimit = 5

    private(set) var journeys: [Journey] = []   // newest first
    /// True while history is being read from disk.
    private(set) var isLoading = false

    /// Shown to the user when saving or loading goes wrong.
    var lastError: String?
    /// Shown to the user when an unfinished journey was rescued.
    var recoveryNotice: String?

    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var hasUnsavedChanges = false
    @ObservationIgnored private var didReadDraft = false
    @ObservationIgnored private var recoveredDraft: Journey?
    @ObservationIgnored private var pendingDraftDeletions: [UUID] = []
    @ObservationIgnored private var saveGeneration = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    /// Does no disk work, so creating the store never slows down launch.
    init() {}

    var favorites: [Journey] { journeys.filter(\.isFavorite) }
    var recents: [Journey] { journeys.filter { !$0.isFavorite } }

    func journey(id: Journey.ID) -> Journey? {
        journeys.first { $0.id == id }
    }

    // MARK: Changes

    func add(_ journey: Journey) {
        journeys.removeAll { $0.id == journey.id }
        journeys.append(journey)
        journeys.sort { $0.startDate > $1.startDate }
        pruneRecents()
        pendingDraftDeletions.append(journey.id)   // crash-recovery copy goes once this is saved
        save()
        if !isLoaded { Task { await loadIfNeeded() } }
    }

    func toggleFavorite(_ id: Journey.ID) {
        guard let index = journeys.firstIndex(where: { $0.id == id }) else { return }
        journeys[index].isFavorite.toggle()
        pruneRecents()
        save()
    }

    func delete(_ id: Journey.ID) {
        journeys.removeAll { $0.id == id }
        save()
    }

    /// Permanently removes every saved journey and its route from this device.
    func deleteAll() {
        journeys = []
        recoveredDraft = nil
        hasUnsavedChanges = false
        isLoaded = true
        saveGeneration += 1
        let generation = saveGeneration

        Task { [weak self] in
            do {
                try await JourneyDiskWriter.shared.deleteHistory(generation: generation)
            } catch {
                self?.lastError = "TrekTrack couldn't delete your journey history. Please try again."
                self?.isLoaded = false   // re-read what's still on disk next time
                TrekLog.storage.error("Delete all failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: Loading

    /// Reads history in the background the first time it's needed. Safe to call repeatedly.
    func loadIfNeeded() async {
        guard !isLoaded else { return }
        if let loadTask {
            await loadTask.value
            return
        }

        isLoading = true
        let includeDraft = !didReadDraft
        didReadDraft = true

        let task = Task { [weak self] in
            let snapshot = await Task.detached(priority: .userInitiated) {
                JourneyStore.readFromDisk(includeDraft: includeDraft)
            }.value
            self?.apply(snapshot)
        }
        loadTask = task
        await task.value
        loadTask = nil
        isLoading = false
    }

    /// Call when the app comes back on screen: finishes a load or save that couldn't happen earlier.
    func refresh() {
        Task {
            await loadIfNeeded()
            if hasUnsavedChanges { save() }
        }
    }

    /// Runs off the main thread.
    nonisolated private static func readFromDisk(includeDraft: Bool) -> HistorySnapshot {
        let draft: Journey? = includeDraft
            ? (try? SecureStorage.read(Journey.self, from: SecureStorage.draftFile)) ?? nil
            : nil

        do {
            let saved = try SecureStorage.read([Journey].self, from: SecureStorage.historyFile) ?? []
            return HistorySnapshot(outcome: .loaded(saved.sorted { $0.startDate > $1.startDate }), draft: draft)
        } catch is DecodingError {
            SecureStorage.quarantine(SecureStorage.historyFile)
            return HistorySnapshot(outcome: .damaged, draft: draft)
        } catch {
            return HistorySnapshot(outcome: .unavailable(error.localizedDescription), draft: draft)
        }
    }

    private func apply(_ snapshot: HistorySnapshot) {
        if let draft = snapshot.draft { recoveredDraft = draft }

        let unsaved = journeys
        switch snapshot.outcome {
        case .loaded(let saved):
            journeys = saved
            isLoaded = true
        case .damaged:
            journeys = []
            isLoaded = true
            lastError = "Your journey history couldn't be read, so TrekTrack started a new one. The old file was kept, not deleted."
            TrekLog.storage.error("Journey history was damaged and has been set aside.")
        case .unavailable(let reason):
            // Usually the device is locked and the file is encrypted. Try again later; never overwrite it.
            TrekLog.storage.notice("History not readable yet: \(reason, privacy: .public)")
            return
        }

        mergeUnsaved(unsaved)
        mergeRecoveredDraft()
        if hasUnsavedChanges { save() }
    }

    /// Keeps anything added before history finished loading.
    private func mergeUnsaved(_ unsaved: [Journey]) {
        guard !unsaved.isEmpty else { return }
        let known = Set(journeys.map(\.id))
        journeys += unsaved.filter { !known.contains($0.id) }
        journeys.sort { $0.startDate > $1.startDate }
        pruneRecents()
        hasUnsavedChanges = true
    }

    /// Adds a journey that was still recording when the app last closed.
    private func mergeRecoveredDraft() {
        guard let draft = recoveredDraft else { return }
        recoveredDraft = nil

        guard draft.points.count > 1 else {
            Task { await JourneyDiskWriter.shared.clearDraft(id: draft.id) }
            return
        }

        if !journeys.contains(where: { $0.id == draft.id }) {
            journeys.append(draft)
            journeys.sort { $0.startDate > $1.startDate }
            pruneRecents()
            recoveryNotice = "TrekTrack closed during a \(draft.mode.journeyNoun.lowercased()), so it saved what was recorded (\(JourneyFormat.distance(draft.distanceMeters))). You'll find it in your history."
        }
        pendingDraftDeletions.append(draft.id)
        hasUnsavedChanges = true
    }

    // MARK: Saving

    /// Saves in the background. Later saves always win over earlier ones.
    private func save() {
        guard isLoaded else {
            hasUnsavedChanges = true
            return
        }
        hasUnsavedChanges = false
        saveGeneration += 1
        let generation = saveGeneration
        let snapshot = journeys
        let draftsToClear = pendingDraftDeletions
        pendingDraftDeletions = []

        Task { [weak self] in
            do {
                try await JourneyDiskWriter.shared.writeHistory(snapshot, generation: generation)
                for id in draftsToClear {
                    await JourneyDiskWriter.shared.clearDraft(id: id)
                }
            } catch {
                guard let self else { return }
                self.hasUnsavedChanges = true
                self.pendingDraftDeletions += draftsToClear
                self.lastError = "TrekTrack couldn't save your journey history. It will try again the next time you open the app."
                TrekLog.storage.error("Save failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Drops non-favorites beyond the newest 5.
    private func pruneRecents() {
        var recentCount = 0
        journeys = journeys.filter { journey in
            if journey.isFavorite { return true }
            recentCount += 1
            return recentCount <= Self.recentLimit
        }
    }
}

// MARK: - Formatting (follows the Miles / Kilometers preference)

enum JourneyFormat {
    static let metersPerMile = 1609.344

    private static var units: UnitPreference { UserPreferences.shared.units }

    /// "1.24 mi" or "2.00 km"
    static func distance(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters)
            .converted(to: units.distanceUnit)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(2))))
    }

    /// "2 mi", "1.5 km" – used for alert benchmarks.
    static func interval(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1)))) \(units.shortName)"
    }

    /// "312 ft" or "95 m"
    static func elevation(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters)
            .converted(to: units.elevationUnit)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// "34:12" or "1:02:03"
    static func duration(_ seconds: TimeInterval) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(max(seconds, 0)).formatted(.time(pattern: pattern))
    }

    /// "17:06 /mi" or "10:38 /km"
    static func pace(distanceMeters: Double, seconds: TimeInterval) -> String {
        guard distanceMeters >= 50, seconds > 0 else { return "—" }
        let secondsPerUnit = seconds / (distanceMeters / units.metersPerUnit)
        return "\(duration(secondsPerUnit)) /\(units.shortName)"
    }

    /// "11.8 mph" or "19.0 km/h"
    static func speed(distanceMeters: Double, seconds: TimeInterval) -> String {
        guard distanceMeters >= 50, seconds > 0 else { return "—" }
        let perHour = (distanceMeters / units.metersPerUnit) / (seconds / 3600)
        return "\(perHour.formatted(.number.precision(.fractionLength(1)))) \(units.speedName)"
    }

    /// "12 min", "1 hr 5 min"
    static func timeLeft(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(seconds, 60))
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
