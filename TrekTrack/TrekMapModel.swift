//
//  TrekMapView.swift
//  TrekTrack
//
//  Created by Anant Parikh on 12/16/26.
//

import Foundation
import SwiftUI
import MapKit
import CoreLocation

// MARK: - Travel modes

/// The two ways TrekTrack can plan a route.
enum TravelMode: String, CaseIterable, Identifiable {
    case walking
    case cycling

    var id: Self { self }

    /// Cycling is drawn first so the dotted walking line sits on top where they overlap.
    static let drawOrder: [TravelMode] = [.cycling, .walking]

    var title: String {
        switch self {
        case .walking: "Walking"
        case .cycling: "Cycling"
        }
    }

    var systemImage: String {
        switch self {
        case .walking: "figure.walk"
        case .cycling: "bicycle"
        }
    }

    var transportType: MKDirectionsTransportType {
        switch self {
        case .walking: .walking
        case .cycling: .cycling
        }
    }

    var color: Color {
        switch self {
        case .walking: .blue
        case .cycling: .green
        }
    }

    /// Walking = dotted line, cycling = solid line.
    var strokeStyle: StrokeStyle {
        switch self {
        case .walking:
            StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round, dash: [1, 10])
        case .cycling:
            StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
        }
    }
}

// MARK: - Map model

/// Shared state for every map in the app: the camera, the user's location,
/// the chosen destination and the calculated routes.
@MainActor
@Observable
final class TrekMapModel {
    enum LocationStatus {
        case notStarted, requesting, active, denied, unavailable
    }

    /// Follows the user once their location is known; falls back to Chicago until then.
    var cameraPosition: MapCameraPosition = .userLocation(
        fallback: .region(
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 41.8781, longitude: -87.6298),
                span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            )
        )
    )

    private(set) var userLocation: CLLocation?
    private(set) var locationStatus: LocationStatus = .notStarted

    private(set) var destination: CLLocationCoordinate2D?
    private(set) var routes: [TravelMode: MKRoute] = [:]
    private(set) var routeErrors: [TravelMode: String] = [:]
    private(set) var isCalculating = false
    var visibleModes: Set<TravelMode> = Set(TravelMode.allCases)

    /// Records the walk or ride in progress.
    let tracker = JourneyTracker()

    @ObservationIgnored private var serviceSession: CLServiceSession?
    @ObservationIgnored private var locationTask: Task<Void, Never>?
    @ObservationIgnored private var routeTask: Task<Void, Never>?

    // MARK: Location

    /// Asks for "While Using the App" permission and starts streaming location updates.
    /// Safe to call more than once.
    func startLocationUpdates() {
        guard locationTask == nil else { return }

        // Holding a service session is what triggers the permission prompt.
        serviceSession = CLServiceSession(authorization: .whenInUse)
        locationStatus = .requesting

        locationTask = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates() {
                    guard let self, !Task.isCancelled else { return }
                    self.handle(update)
                }
            } catch {
                self?.locationStatus = .unavailable
            }
        }
    }

    func stopLocationUpdates() {
        locationTask?.cancel()
        locationTask = nil
        serviceSession?.invalidate()
        serviceSession = nil
    }

    private func handle(_ update: CLLocationUpdate) {
        if update.authorizationDenied
            || update.authorizationDeniedGlobally
            || update.authorizationRestricted {
            locationStatus = .denied
            return
        }

        if update.authorizationRequestInProgress {
            locationStatus = .requesting
            return
        }

        if let location = update.location {
            userLocation = location
            locationStatus = .active
            tracker.record(location)

            // A destination was dropped before we knew where the user was: plan it now.
            if destination != nil, routes.isEmpty, routeErrors.isEmpty, !isCalculating {
                calculateRoutes()
            }
        } else if update.locationUnavailable {
            locationStatus = .unavailable
        }
    }

    // MARK: Routes

    func setDestination(_ coordinate: CLLocationCoordinate2D) {
        guard !tracker.isActive else { return }   // no re-routing mid-journey
        destination = coordinate
        calculateRoutes()
    }

    func clearRoute() {
        routeTask?.cancel()
        routeTask = nil
        destination = nil
        routes = [:]
        routeErrors = [:]
        isCalculating = false
    }

    func toggleVisibility(of mode: TravelMode) {
        if visibleModes.contains(mode) {
            visibleModes.remove(mode)
        } else {
            visibleModes.insert(mode)
        }
    }

    private func calculateRoutes() {
        routeTask?.cancel()
        routes = [:]
        routeErrors = [:]

        guard let destination, let start = userLocation?.coordinate else {
            isCalculating = false
            return
        }

        isCalculating = true

        routeTask = Task { [weak self] in
            for mode in TravelMode.allCases {
                let request = MKDirections.Request()
                request.source = MKMapItem(
                    location: CLLocation(latitude: start.latitude, longitude: start.longitude),
                    address: nil
                )
                request.destination = MKMapItem(
                    location: CLLocation(latitude: destination.latitude, longitude: destination.longitude),
                    address: nil
                )
                request.transportType = mode.transportType

                do {
                    let response = try await MKDirections(request: request).calculate()
                    guard let self, !Task.isCancelled else { return }

                    if let route = response.routes.first {
                        self.routes[mode] = route
                    } else {
                        self.routeErrors[mode] = "No \(mode.title.lowercased()) route found."
                    }
                } catch {
                    guard let self, !Task.isCancelled else { return }
                    self.routeErrors[mode] = "\(mode.title) directions aren't available for this trip."
                }
            }

            guard let self, !Task.isCancelled else { return }
            self.isCalculating = false
            self.fitCameraToRoutes()
        }
    }

    /// Zooms the map so every calculated route is visible.
    private func fitCameraToRoutes() {
        var combined: MKMapRect?
        for route in routes.values {
            let rect = route.polyline.boundingMapRect
            combined = combined.map { $0.union(rect) } ?? rect
        }
        guard let combined else { return }

        let padded = combined.insetBy(
            dx: -combined.size.width * 0.2,
            dy: -combined.size.height * 0.2
        )
        withAnimation(.easeInOut) {
            cameraPosition = .rect(padded)
        }
    }

    // MARK: Status text

    var statusMessage: String? {
        switch locationStatus {
        case .denied:
            return "Location access is off. Allow TrekTrack to use your location in Settings to see where you are and plan routes."
        case .unavailable where userLocation == nil:
            return "Your location isn't available right now."
        default:
            break
        }

        if userLocation == nil {
            return "Finding your location…"
        }
        if destination == nil {
            return "Tap anywhere on the map to drop a destination and see walking and cycling routes."
        }
        return nil
    }
}

// MARK: - Formatting

extension MKRoute {
    /// e.g. "2.4 mi · 48 min"
    var formattedSummary: String {
        let distanceText = Measurement(value: distance, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
        let timeText = Duration.seconds(expectedTravelTime)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return "\(distanceText) · \(timeText)"
    }
}
