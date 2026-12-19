//
//  UserPreferences.swift
//  TrekTrack
//
//  Created by Anant Parikh on 12/18/26.
//

import Foundation
import SwiftUI
import MapKit

// MARK: - Preference values

enum AppearancePreference: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    /// nil = follow the device setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum UnitPreference: String, CaseIterable, Identifiable {
    case imperial, metric

    var id: Self { self }

    var title: String { self == .imperial ? "Miles" : "Kilometers" }
    var shortName: String { self == .imperial ? "mi" : "km" }
    var speedName: String { self == .imperial ? "mph" : "km/h" }
    var metersPerUnit: Double { self == .imperial ? 1609.344 : 1000 }
    var distanceUnit: UnitLength { self == .imperial ? .miles : .kilometers }
    var elevationUnit: UnitLength { self == .imperial ? .feet : .meters }

    /// What the device's region uses.
    static var deviceDefault: UnitPreference {
        switch Locale.current.measurementSystem {
        case .us, .uk: .imperial
        default: .metric
        }
    }
}

enum MapStylePreference: String, CaseIterable, Identifiable {
    case standard, satellite, hybrid

    var id: Self { self }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .satellite: "Satellite"
        case .hybrid: "Hybrid"
        }
    }

    var mapStyle: MapStyle {
        switch self {
        case .standard: .standard
        case .satellite: .imagery(elevation: .realistic)
        case .hybrid: .hybrid(elevation: .realistic)
        }
    }
}

// MARK: - Saved preferences

/// Every user preference in one place, saved to UserDefaults the moment it changes.
/// Views that read these values update automatically.
@MainActor
@Observable
final class UserPreferences {
    static let shared = UserPreferences()

    private enum Key {
        static let appearance = "trekTrackAppearance"
        static let legacyDarkMode = "trekTrackIsDarkMode"        // old setting, migrated
        static let units = "trekTrackUnits"
        static let mapStyle = "trekTrackMapStyle"
        static let alertInterval = "trekTrackBenchmarkMiles"     // existing key, so the saved choice carries over
        static let visibleRoutes = "trekTrackVisibleRoutes"
        static let lastTab = "trekTrackLastTab"
    }

    var appearance: AppearancePreference {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }

    var units: UnitPreference {
        didSet { defaults.set(units.rawValue, forKey: Key.units) }
    }

    var mapStyle: MapStylePreference {
        didSet { defaults.set(mapStyle.rawValue, forKey: Key.mapStyle) }
    }

    /// Alert every N miles or kilometres (0 = off).
    var alertInterval: Double {
        didSet { defaults.set(alertInterval, forKey: Key.alertInterval) }
    }

    /// Which planned routes are drawn on the map.
    var visibleRouteModes: Set<TravelMode> {
        didSet { defaults.set(visibleRouteModes.map(\.rawValue).sorted(), forKey: Key.visibleRoutes) }
    }

    /// The tab TrekTrack reopens on.
    var lastTab: AppTab {
        didSet { defaults.set(lastTab.rawValue, forKey: Key.lastTab) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = Self.readAppearance(defaults)
        units = defaults.string(forKey: Key.units).flatMap(UnitPreference.init(rawValue:)) ?? .deviceDefault
        mapStyle = defaults.string(forKey: Key.mapStyle).flatMap(MapStylePreference.init(rawValue:)) ?? .standard
        alertInterval = Self.readAlertInterval(defaults)
        visibleRouteModes = Self.readVisibleRoutes(defaults)
        lastTab = defaults.string(forKey: Key.lastTab).flatMap(AppTab.init(rawValue:)) ?? .map
    }

    /// Alert spacing in meters (0 = off). Never more often than every ¼ mile / km.
    var alertIntervalMeters: Double {
        guard alertInterval > 0 else { return 0 }
        return max(alertInterval, 0.25) * units.metersPerUnit
    }

    /// Puts every preference back to its default. Journey history is not touched.
    func resetToDefaults() {
        appearance = .system
        units = .deviceDefault
        mapStyle = .standard
        alertInterval = 1
        visibleRouteModes = Set(TravelMode.allCases)
    }

    // MARK: Reading saved values

    private static func readAppearance(_ defaults: UserDefaults) -> AppearancePreference {
        if let raw = defaults.string(forKey: Key.appearance),
           let value = AppearancePreference(rawValue: raw) {
            return value
        }
        // Carry over the old light/dark switch if the user had set it.
        if defaults.object(forKey: Key.legacyDarkMode) != nil {
            return defaults.bool(forKey: Key.legacyDarkMode) ? .dark : .light
        }
        return .system
    }

    private static func readAlertInterval(_ defaults: UserDefaults) -> Double {
        guard let value = defaults.object(forKey: Key.alertInterval) as? Double,
              value.isFinite, value >= 0 else { return 1 }
        return value
    }

    private static func readVisibleRoutes(_ defaults: UserDefaults) -> Set<TravelMode> {
        guard let raw = defaults.stringArray(forKey: Key.visibleRoutes) else {
            return Set(TravelMode.allCases)
        }
        return Set(raw.compactMap(TravelMode.init(rawValue:)))
    }
}
