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

extension TravelMode: Codable {}

extension TravelMode {
    var journeyNoun: String { self == .walking ? "Walk" : "Ride" }
    var startTitle: String { self == .walking ? "Start walk" : "Start ride" }
}

// MARK: - Saved data

/// One recorded GPS sample.
struct JourneyPoint: Codable, Hashable {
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
struct Journey: Codable, Identifiable, Hashable {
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

// MARK: - History store

/// Keeps every favorite plus the 5 most recent non-favorite journeys, saved to protected storage.
/// Never overwrites history it couldn't read, and recovers a journey that was cut off by a crash.
@MainActor
@Observable
final class JourneyStore {
    static let recentLimit = 5

    private(set) var journeys: [Journey] = []   // newest first

    /// Shown to the user when saving or loading goes wrong.
    var lastError: String?
    /// Shown to the user when an unfinished journey was rescued.
    var recoveryNotice: String?

    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var hasUnsavedChanges = false
    @ObservationIgnored private var recoveredDraft: Journey?

    init() {
        recoveredDraft = try? SecureStorage.read(Journey.self, from: SecureStorage.draftFile)
        load()
    }

    var favorites: [Journey] { journeys.filter(\.isFavorite) }
    var recents: [Journey] { journeys.filter { !$0.isFavorite } }

    func journey(id: Journey.ID) -> Journey? {
        journeys.first { $0.id == id }
    }

    func add(_ journey: Journey) {
        ensureLoaded()
        journeys.removeAll { $0.id == journey.id }
        journeys.append(journey)
        journeys.sort { $0.startDate > $1.startDate }
        pruneRecents()
        if save() {
            // Safely in history now, so the crash-recovery copy can go.
            SecureStorage.deleteDraft(matching: journey.id)
        }
    }

    func toggleFavorite(_ id: Journey.ID) {
        ensureLoaded()
        guard let index = journeys.firstIndex(where: { $0.id == id }) else { return }
        journeys[index].isFavorite.toggle()
        pruneRecents()
        save()
    }

    func delete(_ id: Journey.ID) {
        ensureLoaded()
        journeys.removeAll { $0.id == id }
        save()
    }

    /// Permanently removes every saved journey and its route from this device.
    func deleteAll() {
        do {
            try SecureStorage.deleteHistoryFiles()
            journeys = []
            isLoaded = true
            hasUnsavedChanges = false
        } catch {
            lastError = "TrekTrack couldn't delete your journey history. Please try again."
            TrekLog.storage.error("Delete all failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Call when the app comes back on screen: finishes a load or save that couldn't happen earlier.
    func refresh() {
        ensureLoaded()
        if hasUnsavedChanges { save() }
    }

    // MARK: Loading & saving

    private func load() {
        do {
            journeys = try SecureStorage.read([Journey].self, from: SecureStorage.historyFile) ?? []
            isLoaded = true
        } catch is DecodingError {
            // Damaged file: keep it aside instead of overwriting it, and start fresh.
            SecureStorage.quarantine(SecureStorage.historyFile)
            journeys = []
            isLoaded = true
            lastError = "Your journey history couldn't be read, so TrekTrack started a new one. The old file was kept, not deleted."
            TrekLog.storage.error("Journey history was damaged and has been set aside.")
        } catch {
            // Usually the device is locked and the file is encrypted. Try again later; never overwrite it.
            isLoaded = false
            TrekLog.storage.notice("History not readable yet: \(error.localizedDescription, privacy: .public)")
            return
        }
        mergeRecoveredDraft()
    }

    private func ensureLoaded() {
        guard !isLoaded else { return }
        let unsaved = journeys
        load()
        guard isLoaded, !unsaved.isEmpty else { return }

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
            SecureStorage.deleteDraft(matching: draft.id)
            return
        }

        if !journeys.contains(where: { $0.id == draft.id }) {
            journeys.append(draft)
            journeys.sort { $0.startDate > $1.startDate }
            pruneRecents()
            recoveryNotice = "TrekTrack closed during a \(draft.mode.journeyNoun.lowercased()), so it saved what was recorded (\(JourneyFormat.distance(draft.distanceMeters))). You'll find it in your history."
        }

        if save() {
            SecureStorage.deleteDraft(matching: draft.id)
        }
    }

    @discardableResult
    private func save() -> Bool {
        guard isLoaded else {
            hasUnsavedChanges = true
            return false
        }
        do {
            try SecureStorage.write(journeys, to: SecureStorage.historyFile, protection: .whileUnlocked)
            hasUnsavedChanges = false
            return true
        } catch {
            hasUnsavedChanges = true
            lastError = "TrekTrack couldn't save your journey history. It will try again the next time you open the app."
            TrekLog.storage.error("Save failed: \(error.localizedDescription, privacy: .public)")
            return false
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

// MARK: - Settings

enum JourneySettings {
    static let benchmarkKey = "trekTrackBenchmarkMiles"
    static let defaultBenchmarkMiles = 1.0

    /// 0 means mileage alerts are off. Never alerts more often than every ¼ mile.
    static var benchmarkMiles: Double {
        let value = UserDefaults.standard.object(forKey: benchmarkKey) as? Double ?? defaultBenchmarkMiles
        guard value.isFinite, value > 0 else { return 0 }
        return max(value, 0.25)
    }
}

// MARK: - Formatting (miles / feet)

enum JourneyFormat {
    static let metersPerMile = 1609.344

    /// "1.24 mi"
    static func distance(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters)
            .converted(to: .miles)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(2))))
    }

    /// "2 mi", "1.5 mi"
    static func miles(_ miles: Double) -> String {
        "\(miles.formatted(.number.precision(.fractionLength(0...1)))) mi"
    }

    /// "312 ft"
    static func elevation(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters)
            .converted(to: .feet)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// "34:12" or "1:02:03"
    static func duration(_ seconds: TimeInterval) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(max(seconds, 0)).formatted(.time(pattern: pattern))
    }

    /// "17:06 /mi"
    static func pace(distanceMeters: Double, seconds: TimeInterval) -> String {
        guard distanceMeters >= 50, seconds > 0 else { return "—" }
        let secondsPerMile = seconds / (distanceMeters / metersPerMile)
        return "\(duration(secondsPerMile)) /mi"
    }

    /// "11.8 mph"
    static func speed(distanceMeters: Double, seconds: TimeInterval) -> String {
        guard distanceMeters >= 50, seconds > 0 else { return "—" }
        let mph = (distanceMeters / metersPerMile) / (seconds / 3600)
        return "\(mph.formatted(.number.precision(.fractionLength(1)))) mph"
    }

    /// "12 min", "1 hr 5 min"
    static func timeLeft(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(seconds, 60))
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
