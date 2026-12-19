# TrekTrack

A SwiftUI walking and cycling companion: see where you are, compare walking and cycling routes,
record journeys with live stats and alerts, and keep a history of your favorite routes.

## Running the app
1. Open `TrekTrack.xcodeproj` in Xcode 27 and run on an **iPhone** simulator.
2. Tap **Allow While Using App** when asked for location access.
3. The shared scheme starts the simulator at Barrington High School (`BarringtonHighSchool.gpx`).
   To test a moving journey, choose a moving location in Device Hub's Location setting.
4. Tap the map to drop a destination, then tap **Start** to record a walk or ride.

## Features
- Live current location on the map
- Walking and cycling route overlays with distance and travel time
- Journey recording: distance, time, pace, elevation, time left and arrival alerts
- Journey history with favorites, details and "plan a route back here"
- Encrypted on-device storage and crash recovery
- Light / dark / device appearance, miles or kilometers, map styles, saved preferences
- Tab navigation: Map, History, Settings

## Requirements
iOS 27 · Xcode 27 · SwiftUI, MapKit, CoreLocation, UserNotifications

## Sources
### Stack Overflow Posts
- [MapCameraPosition](https://stackoverflow.com/questions/79151605/how-to-initialize-swiftui-map-camera-on-users-location)
- [MapCameraPosition](https://stackoverflow.com/questions/78228689/how-to-adjust-mapcameraposition-for-polyline)
- [MapPolyline](https://stackoverflow.com/questions/77526711/swiftui-map-mappolyline-not-showing)
- [CLServiceSession](https://stackoverflow.com/questions/79044070/watchos-11-location-authorisation-dialog)
- [CLBackgroundActivitySession](https://stackoverflow.com/questions/79159088/clbackgroundactivitysession-crash-issue)
- [UserNotifications](https://stackoverflow.com/questions/79172250/ios-user-notifications-prerequisites-for-a-scheduled-notification-to-appear)
- [@AppStorage](https://stackoverflow.com/questions/76606977/swift-is-there-any-way-to-use-appstorage-with-observable)
- [UserDefaults](https://stackoverflow.com/questions/76343695/userdefaults-observableobject-and-swiftui)
- [FileManager + JSONEncoder](https://stackoverflow.com/questions/58410458/how-to-write-json-to-file-locally-with-filemanger-and-jsonencoder-swift)
- [ScrollView + ZStack](https://stackoverflow.com/questions/70525368/how-to-prevent-covering-a-scrollview-embedded-in-zstack-when-scrolling-to-the-bo)
- [MapCameraPosition + MapKit](https://stackoverflow.com/questions/77111270/ios-17-mapkit-swiftui-zoom-out-when-the-button-selected)
- [MapKit + User Location](https://stackoverflow.com/questions/78023976/how-to-make-mapkit-map-center-user-location-smoothly-similar-to-apple-maps)
- [MapKit + Route Drawing](https://stackoverflow.com/questions/78509247/in-mapkit-how-would-i-show-users-location-and-draw-a-polyline-to-a-predetermined)
- [MapPolyline Performance](https://stackoverflow.com/questions/78462624/performance-issues-with-ios-17s-mappolyline-in-swiftui)
- [UserAnnotation](https://stackoverflow.com/questions/77155133/userannotation-function-doesnt-work-with-new-swiftui-map-api-from-mapkit)
- [CoreLocation](https://stackoverflow.com/questions/79369661/corelocation-not-working-in-swift-but-only-on-macos)
- [CLLocationManager + SwiftUI](https://stackoverflow.com/questions/56553527/show-user-location-on-map-swiftui)
- [Live Location Updates](https://stackoverflow.com/questions/62763112/swiftui-live-location-update)
- [Live Path Rendering](https://stackoverflow.com/questions/63053686/render-live-path-in-mapkit-in-swiftui)
- [@Binding + SwiftUI](https://stackoverflow.com/questions/78545213/swiftui-trying-to-pass-variables-between-views-with-binding-but-keep-getting-e)
- [Live Map Coordinates](https://stackoverflow.com/questions/75087184/swiftui-display-live-map-coordinates-while-moving)

### Sources (Misc.)
- Outfit font, © 2021 The Outfit Project Authors (github.com/Outfitio/Outfit-Fonts), SIL Open Font License 1.1.
