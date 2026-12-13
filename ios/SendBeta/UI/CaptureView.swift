import SwiftUI
import PhotosUI

/// Capture: record with the camera or import a climbing video, then open the analyzer.
struct CaptureView: View {
    /// Set when opened from a route's "Log an attempt".
    var route: Route?

    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var recordedURL: URL?
    @State private var importing = false
    @State private var importProgress = 0.0
    @State private var pushed: AppRoute?
    @State private var showTripod = false
    @State private var tripodURL: URL?

    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            VStack(spacing: 18) {
                header
                viewfinder
                controls
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbarBackground(Color.ink, for: .navigationBar)
        .navigationDestination(item: $pushed) { $0.view }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            importing = true
            importProgress = 0
            Task {
                if let url = await PickedMovie.load(item, progress: { importProgress = $0 }) {
                    pushed = .analyzerNew(url, source: "Imported video", route: route)
                } else {
                    Toast.show("Couldn't import that video")
                }
                importing = false
                pickerItem = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera, onDismiss: {
            // Push only once the camera is gone, so the navigation isn't dropped
            if let url = recordedURL {
                recordedURL = nil
                pushed = .analyzerNew(url, source: "Recorded attempt", route: route)
            }
        }) {
            CameraPicker(mode: .video, onVideo: { url in recordedURL = url })
                .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showTripod, onDismiss: {
            if let url = tripodURL {
                tripodURL = nil
                pushed = .analyzerNew(url, source: "Tripod recording", route: route)
            }
        }) {
            TripodView { url in tripodURL = url }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow("New attempt", color: .lime)
            Text(route.map { "Capture · \($0.name)" } ?? "Capture beta")
                .font(.system(size: 28, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            Text("Frame the full wall and keep the climber in view")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private var viewfinder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.white.opacity(0.06))
            CornerBrackets()
                .stroke(Color.lime, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .padding(18)
            VStack(spacing: 14) {
                if importing {
                    Image(systemName: "film")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Color.lime)
                    LabeledProgressBar(title: "Importing video", value: importProgress, dark: true)
                        .frame(maxWidth: 260)
                    Text("Then the analyzer opens and tracks your movement.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                } else {
                    PhotosPicker(selection: $pickerItem, matching: .videos) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(Color.ink)
                            .frame(width: 84, height: 84)
                            .background(Color.lime, in: Circle())
                    }
                    Text("Import a climbing video")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("or tap the red button to record")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            VStack {
                Spacer()
                Label("Keep the climber inside the frame", systemImage: "figure.climbing")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.35), in: Capsule())
                    .padding(.bottom, 30)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var controls: some View {
        HStack {
            PhotosPicker(selection: $pickerItem, matching: .videos) {
                controlLabel("Gallery", systemImage: "photo.on.rectangle")
            }
            Spacer()
            Button {
                if CameraPicker.isAvailable {
                    showCamera = true
                } else {
                    Toast.show("No camera here (simulator?). Import a video instead.")
                }
            } label: {
                ZStack {
                    Circle().stroke(Color.white, lineWidth: 4).frame(width: 82, height: 82)
                    Circle().fill(Color(hex: 0xE5484D)).frame(width: 64, height: 64)
                }
            }
            .accessibilityLabel("Record")
            Spacer()
            Button {
                if CameraPicker.isAvailable {
                    showTripod = true
                } else {
                    Toast.show("No camera here (simulator?). Import a video instead.")
                }
            } label: {
                controlLabel("Tripod", systemImage: "camera.metering.center.weighted")
            }
            .accessibilityHint("Records by itself when a climber steps into the frame")
        }
        .padding(.horizontal, 12)
    }

    private func controlLabel(_ title: String, systemImage: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(width: 52, height: 52)
                .background(Color.white.opacity(0.12), in: Circle())
            Text(title).font(.caption.weight(.semibold))
        }
        .foregroundStyle(.white)
    }
}

/// The four corner marks of a camera viewfinder.
struct CornerBrackets: Shape {
    var length: CGFloat = 34

    func path(in rect: CGRect) -> Path {
        var p = Path()
        // top-left
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + length))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))
        // top-right
        p.move(to: CGPoint(x: rect.maxX - length, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + length))
        // bottom-right
        p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - length))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - length, y: rect.maxY))
        // bottom-left
        p.move(to: CGPoint(x: rect.minX + length, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - length))
        return p
    }
}
