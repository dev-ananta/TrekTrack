//
//  Journey.swift
//  TrekTrack
//
//  Created by Anant Parikh on 12/17/26.
//

import Foundation
import CoreLocation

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

/// Keeps every favorite plus the 5 most recent non-favorite journeys, saved to disk.
@MainActor
@Observable
final class JourneyStore {
    static let recentLimit = 5

    private(set) var journeys: [Journey] = []   // newest first

    @ObservationIgnored private let fileURL: URL

    init() {
        fileURL = URL.applicationSupportDirectory
            .appending(path: "TrekTrack", directoryHint: .isDirectory)
            .appending(path: "journeys.json")
        load()
    }

    var favorites: [Journey] { journeys.filter(\.isFavorite) }
    var recents: [Journey] { journeys.filter { !$0.isFavorite } }

    func journey(id: Journey.ID) -> Journey? {
        journeys.first { $0.id == id }
    }

    func add(_ journey: Journey) {
        journeys.insert(journey, at: 0)
        journeys.sort { $0.startDate > $1.startDate }
        pruneRecents()
        save()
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

    /// Drops non-favorites beyond the newest 5.
    private func pruneRecents() {
        var recentCount = 0
        journeys = journeys.filter { journey in
            if journey.isFavorite { return true }
            recentCount += 1
            return recentCount <= Self.recentLimit
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        journeys = (try? JSONDecoder().decode([Journey].self, from: data)) ?? []
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(journeys)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("TrekTrack: couldn't save journeys – \(error)")
        }
    }
}

// MARK: - Settings

enum JourneySettings {
    static let benchmarkKey = "trekTrackBenchmarkMiles"
    static let defaultBenchmarkMiles = 1.0

    /// 0 means mileage alerts are off.
    static var benchmarkMiles: Double {
        UserDefaults.standard.object(forKey: benchmarkKey) as? Double ?? defaultBenchmarkMiles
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
