import SwiftUI
import AVFoundation

/// Full-screen tripod mode: prop the phone up facing the wall, tap Auto, and it records each
/// climb by itself. The finished clip opens in the analyzer.
struct TripodView: View {
    /// Called with the recorded clip (nil = cancelled / nothing recorded).
    let onFinish: (URL?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var recorder = TripodRecorder()
    @State private var phase: TripodRecorder.Phase = .setup
    @State private var bodySeen = false
    @State private var permissionDenied = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: recorder.session).ignoresSafeArea()
            if isRecording {
                RoundedRectangle(cornerRadius: 0).stroke(Color(hex: 0xE5484D), lineWidth: 6).ignoresSafeArea()
            }
            VStack {
                topBar
                Spacer()
                statusPill
                controls
            }
            .padding(20)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task { await start() }
        .onDisappear {
            recorder.stopSession()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var isRecording: Bool {
        if case .recording = phase { return true }
        return false
    }

    private var isAuto: Bool {
        switch phase {
        case .arming, .watching: true
        case .recording: true
        default: false
        }
    }

    // MARK: Pieces

    private var topBar: some View {
        HStack {
            Button { close(nil) } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.black.opacity(0.45), in: Circle())
            }
            .accessibilityLabel("Close")
            Spacer()
            Label(bodySeen ? "Climber in view" : "No climber", systemImage: bodySeen ? "figure.climbing" : "figure.stand")
                .font(.caption.weight(.bold))
                .foregroundStyle(bodySeen ? Color.ink : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(bodySeen ? Color.lime : Color.black.opacity(0.45), in: Capsule())
        }
    }

    private var statusPill: some View {
        Group {
            switch phase {
            case .setup:
                Text("Starting camera…")
            case .unavailable(let reason):
                Text(reason)
            case .idle:
                Text(permissionDenied ? "Camera access is off. Turn it on in Settings › SendBeta."
                     : "Prop the phone up facing the wall, then tap Auto. Recording starts when you step on and stops when you leave the frame.")
            case .arming(let left):
                Text("Watching in \(left)… get to the wall")
            case .watching:
                Text("Waiting for a climber…")
            case .recording(let since):
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text("● Recording \(Fmt.clock(Int(context.date.timeIntervalSince(since) * 1000)))")
                }
            case .finishing:
                Text("Climber left the frame. Saving…")
            }
        }
        .font(.subheadline.weight(.semibold))
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.bottom, 16)
    }

    private var controls: some View {
        HStack {
            Button {
                if isAuto && !isRecording { recorder.disarm() } else if !isRecording { recorder.arm() }
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: isAuto ? "eye.fill" : "eye")
                        .font(.title2)
                        .frame(width: 60, height: 60)
                        .background(isAuto ? Color.lime : Color.white.opacity(0.15), in: Circle())
                        .foregroundStyle(isAuto ? Color.ink : .white)
                    Text(isAuto ? "Auto on" : "Auto").font(.caption.weight(.semibold)).foregroundStyle(.white)
                }
            }
            .disabled(!ready || isRecording)
            Spacer()
            Button { recorder.toggleManual() } label: {
                ZStack {
                    Circle().stroke(Color.white, lineWidth: 4).frame(width: 82, height: 82)
                    if isRecording {
                        RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xE5484D)).frame(width: 32, height: 32)
                    } else {
                        Circle().fill(Color(hex: 0xE5484D)).frame(width: 64, height: 64)
                    }
                }
            }
            .accessibilityLabel(isRecording ? "Stop recording" : "Record now")
            .disabled(!ready || phase == .finishing)
            Spacer()
            Color.clear.frame(width: 60, height: 60)
        }
        .padding(.horizontal, 12)
    }

    private var ready: Bool {
        switch phase {
        case .setup, .unavailable: false
        default: !permissionDenied
        }
    }

    // MARK: Lifecycle

    private func start() async {
        recorder.onPhase = { phase = $0 }
        recorder.onBodySeen = { bodySeen = $0 }
        recorder.onFinished = { url in
            if let url { close(url) } else { Toast.show("Nothing was recorded. Try again.") }
        }
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard granted else {
            permissionDenied = true
            phase = .idle
            return
        }
        _ = await AVCaptureDevice.requestAccess(for: .audio) // video still works without sound
        UIApplication.shared.isIdleTimerDisabled = true // the phone must not lock on the tripod
        recorder.configure()
    }

    private func close(_ url: URL?) {
        onFinish(url)
        dismiss()
    }
}

/// Live camera picture for the tripod screen.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
