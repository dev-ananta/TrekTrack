//
//  JourneyTracker.swift
//  TrekTrack
//
//  Created by Anant Parikh on 12/17/26.
//

import Foundation
import SwiftUI
import MapKit
import CoreLocation
import UserNotifications
import os

// MARK: - Live tracking

@MainActor
@Observable
final class JourneyTracker {
    struct Active {
        let id = UUID()
        let mode: TravelMode
        let startDate: Date
        let route: MKRoute?
        let destination: CLLocationCoordinate2D?
        let benchmarkMiles: Double

        var points: [JourneyPoint] = []
        var distanceMeters: Double = 0
        var elevationGainMeters: Double = 0
        var elevationLossMeters: Double = 0
        var currentAltitude: Double?
        var lastLocation: CLLocation?
        var nextBenchmarkMiles: Double
        var sentFiveMinuteWarning = false
        var hasArrived = false
        /// True while GPS readings are too rough to count (weak signal or approximate location).
        var isWaitingForAccurateFix = false

        init(mode: TravelMode, route: MKRoute?, destination: CLLocationCoordinate2D?, benchmarkMiles: Double) {
            self.mode = mode
            self.startDate = .now
            self.route = route
            self.destination = destination
            self.benchmarkMiles = benchmarkMiles
            self.nextBenchmarkMiles = benchmarkMiles
        }

        var coordinates: [CLLocationCoordinate2D] { points.map(\.coordinate) }

        func makeJourney(endDate: Date) -> Journey {
            Journey(
                id: id,
                mode: mode,
                startDate: startDate,
                endDate: endDate,
                distanceMeters: distanceMeters,
                elevationGainMeters: elevationGainMeters,
                elevationLossMeters: elevationLossMeters,
                points: points
            )
        }

        /// Distance still to cover, or nil for a journey without a destination.
        var remainingMeters: Double? {
            guard let route, let destination else { return nil }
            if hasArrived { return 0 }
            let alongRoute = max(route.distance - distanceMeters, 0)
            guard let lastLocation else { return route.distance }
            let straightLine = lastLocation.distance(
                from: CLLocation(latitude: destination.latitude, longitude: destination.longitude)
            )
            return max(alongRoute, straightLine)
        }

        /// Uses your real pace once you've moved a bit, otherwise Apple's route estimate.
        func timeRemaining(now: Date) -> TimeInterval? {
            guard let route, let remaining = remainingMeters else { return nil }
            if hasArrived { return 0 }
            let elapsed = now.timeIntervalSince(startDate)
            if distanceMeters >= 200, elapsed >= 60 {
                return remaining / (distanceMeters / elapsed)
            }
            return route.expectedTravelTime * remaining / max(route.distance, 1)
        }
    }

    private(set) var active: Active?
    var isActive: Bool { active != nil }

    @ObservationIgnored private var altitudeAnchor: Double?
    @ObservationIgnored private var backgroundSession: AnyObject?
    @ObservationIgnored private var accuracySession: CLServiceSession?
    @ObservationIgnored private var lastDraftSave: Date = .distantPast

    func start(mode: TravelMode,
               route: MKRoute?,
               destination: CLLocationCoordinate2D?,
               startLocation: CLLocation?,
               benchmarkMiles: Double) {
        active = Active(mode: mode, route: route, destination: destination, benchmarkMiles: benchmarkMiles)
        altitudeAnchor = nil
        lastDraftSave = .distantPast

        #if os(iOS)
        // Keeps location (and alerts) flowing while the phone is locked – only while recording.
        backgroundSession = CLBackgroundActivitySession()
        #endif

        // Asks for precise location just for this journey, even if the user normally shares approximate.
        accuracySession = CLServiceSession(authorization: .whenInUse, fullAccuracyPurposeKey: "JourneyTracking")

        if let startLocation { record(startLocation) }

        Task { await JourneyNotifications.requestAuthorization() }
    }

    /// Ends the journey. The crash-recovery copy is kept until the store has saved the result.
    func finish() -> Journey? {
        guard let journey = active else { return nil }
        stopTracking(deleteDraft: journey.points.isEmpty)
        guard !journey.points.isEmpty else { return nil }
        return journey.makeJourney(endDate: .now)
    }

    func discard() {
        stopTracking(deleteDraft: true)
    }

    private func stopTracking(deleteDraft: Bool) {
        active = nil
        altitudeAnchor = nil
        #if os(iOS)
        (backgroundSession as? CLBackgroundActivitySession)?.invalidate()
        #endif
        backgroundSession = nil
        accuracySession?.invalidate()
        accuracySession = nil

        if deleteDraft {
            do {
                try SecureStorage.delete(SecureStorage.draftFile)
            } catch {
                TrekLog.storage.error("Couldn't remove journey draft: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: Recording

    func record(_ location: CLLocation) {
        guard var journey = active else { return }

        // Skip stale cached locations.
        guard location.timestamp > journey.startDate.addingTimeInterval(-30) else { return }

        // Skip rough fixes, but let the screen say why distance isn't moving.
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 50 else {
            if !journey.isWaitingForAccurateFix {
                journey.isWaitingForAccurateFix = true
                active = journey
            }
            return
        }
        journey.isWaitingForAccurateFix = false

        updateElevation(&journey, with: location)

        if let last = journey.lastLocation {
            let step = location.distance(from: last)
            guard step >= 3 else {          // ignore GPS jitter while standing still
                active = journey
                return
            }
            journey.distanceMeters += step
        }
        journey.lastLocation = location
        journey.points.append(JourneyPoint(location))

        let now = Date.now
        checkBenchmarks(&journey, now: now)
        checkTimeRemaining(&journey, now: now)
        checkArrival(&journey, location: location, now: now)

        active = journey

        if now.timeIntervalSince(lastDraftSave) >= 30 {
            saveDraft(journey, now: now)
        }
    }

    /// Saves the journey so far, so a crash or forced quit doesn't lose it.
    private func saveDraft(_ journey: Active, now: Date) {
        lastDraftSave = now
        let draft = journey.makeJourney(endDate: journey.points.last?.timestamp ?? now)
        do {
            try SecureStorage.write(draft, to: SecureStorage.draftFile, protection: .afterFirstUnlock)
        } catch {
            TrekLog.storage.error("Couldn't save journey draft: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func updateElevation(_ journey: inout Active, with location: CLLocation) {
        guard location.verticalAccuracy > 0, location.verticalAccuracy <= 20 else { return }
        journey.currentAltitude = location.altitude

        guard let anchor = altitudeAnchor else {
            altitudeAnchor = location.altitude
            return
        }
        // Only count changes over 3 m so altitude noise doesn't inflate the climb.
        let change = location.altitude - anchor
        if change >= 3 {
            journey.elevationGainMeters += change
            altitudeAnchor = location.altitude
        } else if change <= -3 {
            journey.elevationLossMeters += -change
            altitudeAnchor = location.altitude
        }
    }

    // MARK: Notifications

    private func checkBenchmarks(_ journey: inout Active, now: Date) {
        guard journey.benchmarkMiles > 0 else { return }
        let milesSoFar = journey.distanceMeters / JourneyFormat.metersPerMile

        while milesSoFar >= journey.nextBenchmarkMiles {
            let elapsed = now.timeIntervalSince(journey.startDate)
            var body = "Time \(JourneyFormat.duration(elapsed)) · Pace \(JourneyFormat.pace(distanceMeters: journey.distanceMeters, seconds: elapsed))"
            if let left = journey.timeRemaining(now: now) {
                body += " · About \(JourneyFormat.timeLeft(left)) to go"
            }
            let verb = journey.mode == .walking ? "walked" : "ridden"
            JourneyNotifications.send(
                title: "\(JourneyFormat.miles(journey.nextBenchmarkMiles)) \(verb)",
                body: body
            )
            journey.nextBenchmarkMiles += journey.benchmarkMiles
        }
    }

    private func checkTimeRemaining(_ journey: inout Active, now: Date) {
        guard !journey.sentFiveMinuteWarning,
              !journey.hasArrived,
              let route = journey.route,
              route.expectedTravelTime > 600,           // only for trips longer than 10 min
              let left = journey.timeRemaining(now: now),
              left <= 300 else { return }

        journey.sentFiveMinuteWarning = true
        let remaining = journey.remainingMeters.map { JourneyFormat.distance($0) } ?? ""
        JourneyNotifications.send(
            title: "About 5 minutes to go",
            body: "\(remaining) left · \(JourneyFormat.distance(journey.distanceMeters)) done so far"
        )
    }

    private func checkArrival(_ journey: inout Active, location: CLLocation, now: Date) {
        guard !journey.hasArrived, let destination = journey.destination else { return }
        let distanceToGo = location.distance(
            from: CLLocation(latitude: destination.latitude, longitude: destination.longitude)
        )
        guard distanceToGo <= 30 else { return }

        journey.hasArrived = true
        let elapsed = now.timeIntervalSince(journey.startDate)
        JourneyNotifications.send(
            title: "You've arrived",
            body: "\(JourneyFormat.distance(journey.distanceMeters)) in \(JourneyFormat.duration(elapsed)). Tap Finish to save this \(journey.mode.journeyNoun.lowercased())."
        )
    }
}

// MARK: - Local notifications

enum JourneyNotifications {
    static func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])
    }

    static func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// Shows journey alerts as banners even while TrekTrack is on screen.
nonisolated final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// Tapping a journey alert takes the user straight to the live map.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            AppNavigation.shared.showMap()
        }
    }
}

// MARK: - Map model hooks

extension TrekMapModel {
    func startJourney(_ mode: TravelMode) {
        guard !tracker.isActive else { return }
        let route = routes[mode]
        if route != nil { visibleModes = [mode] }

        tracker.start(
            mode: mode,
            route: route,
            destination: route == nil ? nil : destination,
            startLocation: userLocation,
            benchmarkMiles: JourneySettings.benchmarkMiles
        )
        withAnimation(.easeInOut) {
            cameraPosition = .userLocation(fallback: .automatic)
        }
    }

    func finishJourney() -> Journey? {
        let journey = tracker.finish()
        clearRoute()
        visibleModes = Set(TravelMode.allCases)
        return journey
    }

    func discardJourney() {
        tracker.discard()
        clearRoute()
        visibleModes = Set(TravelMode.allCases)
    }
}
