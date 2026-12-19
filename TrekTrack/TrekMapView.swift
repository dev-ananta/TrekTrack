//
//  TrekMapView.swift
//  TrekTrack
//
//  Created by Anant Parikh on 12/16/26.
//

import SwiftUI
import MapKit

// MARK: - Map

struct TrekMapView: View {
    @Bindable var model: TrekMapModel

    var body: some View {
        MapReader { proxy in
            Map(position: $model.cameraPosition) {
                // Blue "you are here" dot
                UserAnnotation()

                // Planned route overlays
                ForEach(TravelMode.drawOrder) { mode in
                    if model.visibleModes.contains(mode), let route = model.routes[mode] {
                        MapPolyline(route)
                            .stroke(mode.color, style: mode.strokeStyle)
                    }
                }

                // Path covered so far on the current journey
                if let journey = model.tracker.active, journey.points.count > 1 {
                    MapPolyline(coordinates: journey.coordinates)
                        .stroke(.orange, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }

                // Destination pin
                if let destination = model.destination {
                    Marker("Destination", systemImage: "flag.checkered", coordinate: destination)
                        .tint(.red)
                }
            }
            .mapStyle(.standard)
            .mapControls {
                MapUserLocationButton()
                MapCompass()
                MapScaleView()
            }
            .onTapGesture { screenPoint in
                if let coordinate = proxy.convert(screenPoint, from: .local) {
                    model.setDestination(coordinate)
                }
            }
        }
    }
}

// MARK: - Panel under / over the map

/// Shows the live journey while one is running, otherwise the route planner.
struct MapCompanionPanel: View {
    let model: TrekMapModel
    let store: JourneyStore

    var body: some View {
        if model.tracker.isActive {
            ActiveJourneyPanel(model: model, store: store)
        } else {
            RouteSummaryPanel(model: model)
        }
    }
}

// MARK: - Route planner

struct RouteSummaryPanel: View {
    let model: TrekMapModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Label("Routes", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.headline)

                Spacer(minLength: 8)

                if model.isCalculating {
                    ProgressView()
                        .controlSize(.small)
                }

                if model.destination != nil {
                    Button("Clear") {
                        model.clearRoute()
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }

            if let message = model.statusMessage {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if model.destination != nil {
                ForEach(TravelMode.allCases) { mode in
                    RouteRow(
                        mode: mode,
                        route: model.routes[mode],
                        errorMessage: model.routeErrors[mode],
                        isCalculating: model.isCalculating,
                        isVisible: model.visibleModes.contains(mode),
                        canStart: model.userLocation != nil,
                        toggle: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                model.toggleVisibility(of: mode)
                            }
                        },
                        start: { model.startJourney(mode) }
                    )
                }

                if model.canRetryRoutes {
                    Button("Try again", systemImage: "arrow.clockwise") {
                        model.retryRoutes()
                    }
                    .font(.subheadline.weight(.semibold))
                }
            } else if model.userLocation != nil {
                Text("Or just start tracking:")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    ForEach(TravelMode.allCases) { mode in
                        Button {
                            model.startJourney(mode)
                        } label: {
                            Label(mode.startTitle, systemImage: mode.systemImage)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(mode.color)
                    }
                }
            }
        }
    }
}

private struct RouteRow: View {
    let mode: TravelMode
    let route: MKRoute?
    let errorMessage: String?
    let isCalculating: Bool
    let isVisible: Bool
    let canStart: Bool
    let toggle: () -> Void
    let start: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    Image(systemName: mode.systemImage)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(mode.color.opacity(isVisible && route != nil ? 1 : 0.35), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.title)
                            .font(.subheadline.weight(.semibold))

                        Text(detailText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    if route != nil {
                        Image(systemName: isVisible ? "eye.fill" : "eye.slash")
                            .foregroundStyle(isVisible ? mode.color : .secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(route == nil)
            .accessibilityLabel("\(mode.title) route")
            .accessibilityValue(route == nil ? detailText : (isVisible ? "Shown on map, \(detailText)" : "Hidden"))
            .accessibilityHint("Shows or hides this route on the map.")

            if route != nil {
                Button("Start", action: start)
                    .buttonStyle(.borderedProminent)
                    .tint(mode.color)
                    .controlSize(.small)
                    .disabled(!canStart)
                    .accessibilityLabel("Start \(mode.title.lowercased()) journey")
            }
        }
    }

    private var detailText: String {
        if let route { return route.formattedSummary }
        if let errorMessage { return errorMessage }
        return isCalculating ? "Calculating…" : "Waiting for your location…"
    }
}
