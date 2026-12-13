# SendBeta for iOS

A native SwiftUI version of the SendBeta Android app, with the same screens and features.

## Run it

1. On a Mac with **Xcode 16 or newer**, open `ios/SendBeta.xcodeproj`.
2. Select the **SendBeta** target → **Signing & Capabilities** → pick your **Team** (a free Apple ID works for running on your own iPhone).
3. Choose an iPhone simulator or your iPhone and press **Run** (⌘R).

Requires **iOS 17** or later. There are no third-party dependencies.

> If Xcode refuses to open the project, regenerate it with [XcodeGen](https://github.com/yonaskolb/XcodeGen):
> `brew install xcodegen && cd ios && xcodegen`

### Testing tips
- **Simulator:** there's no camera, so use **Import** with a video. Drag an `.mp4` onto the simulator to add it to Photos first. Set a Toronto location with **Features → Location → Custom Location** (e.g. 43.6453, -79.3806).
- **Pose detection** (Apple Vision) is most reliable on a real iPhone. Some simulators can't run Vision's body-pose model; the analyzer then says "Pose analysis unavailable", and playback and markers still work.

## Tests

Unit tests live in `SendBetaTests/` (pose blending and smoothing, gym opening hours, and the
marker JSON shared with the Android app). Run them in Xcode with **⌘U**, or from Terminal:

```bash
xcodebuild test -project SendBeta.xcodeproj -scheme SendBeta -destination 'platform=iOS Simulator,name=iPhone 16'
```

## How the Android app maps to iOS

| Android (Kotlin) | iOS (Swift) |
|---|---|
| Fragments + BottomNavigationView | SwiftUI `TabView` + `NavigationStack` per tab (`App/RootView.swift`) |
| Room entities, DAOs, migrations | SwiftData `@Model` classes `Gym`, `Route`, `Attempt` (`Data/Models.swift`); `Route.attempts` cascades on delete |
| `SendBetaRepository` | `DataStore` (writes that touch files + the database) and `@Query` in views for live lists |
| `SeedData` (12 Toronto gyms + samples) | `Data/SeedData.swift`, run on first launch |
| Video & photo files in `filesDir` | `Documents/videos` and `Documents/route_photos`, stored by **file name** (iOS app paths change between installs) |
| ML Kit Pose Detection + `MediaMetadataRetriever` | Apple Vision `VNDetectHumanBodyPoseRequest` + `AVAssetImageGenerator` (`Analysis/PoseAnalyzer.swift`) |
| `VideoView` / `MediaPlayer` | `AVPlayer` in an `AVPlayerLayer` (no system controls, so the overlay can take taps) |
| Custom `View` + `Canvas`/`Paint` overlays | SwiftUI `Canvas` (`AnalyzerOverlay`, `RoutePhotoCanvas`) |
| osmdroid (OpenStreetMap) | MapKit for SwiftUI (`UI/GymsMapView.swift`); directions open Apple Maps |
| Camera / file picker intents | `UIImagePickerController` (camera) and `PhotosPicker` (library) |
| `MaterialAlertDialogBuilder`, Toast | `.alert`, `.confirmationDialog`, sheets, and a small `Toast` overlay |

Marker data (video annotations and route-photo marks) uses **the same JSON format** as the Android app.

### Differences worth knowing
- Vision tracks 19 body points rather than ML Kit's 33, so the skeleton has no finger or toe tips. It does have a neck point. The hip path, coverage, climb height and highest-reach summary work the same way.
- The playback clock reads `AVPlayer`'s precise time every screen refresh, so the Android "predicted position" workaround isn't needed.
- Swipe left on a route for **Edit / Delete**. Touch and hold an attempt or a Start/Crux/Finish row for its options (Android's long-press).

## Project layout

```
ios/
├── SendBeta.xcodeproj
├── project.yml              # XcodeGen fallback
└── SendBeta/
    ├── App/                 # @main app, tabs, navigation routes, splash
    ├── Data/                # SwiftData models, seed data, files, DataStore
    ├── Analysis/            # pose analysis, video markers, route-photo marks
    ├── UI/                  # every screen + shared components
    └── Assets.xcassets      # app icon, accent colour
```
