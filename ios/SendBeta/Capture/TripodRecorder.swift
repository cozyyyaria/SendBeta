import AVFoundation
import Vision
import UIKit

/// Tripod mode: the phone watches the wall and records by itself. Recording starts once a
/// climber's body has been seen for a moment, and stops a few seconds after they leave the frame.
/// Frames come from one AVCaptureVideoDataOutput: Vision checks a few of them per second for a
/// body, and every frame goes to an AVAssetWriter while recording.
final class TripodRecorder: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate,
                            AVCaptureAudioDataOutputSampleBufferDelegate {

    enum Phase: Equatable {
        case setup
        case unavailable(String)
        case idle               // preview only, auto mode off
        case arming(Int)        // seconds left before watching (time to walk to the wall)
        case watching           // waiting for a climber
        case recording(Date)
        case finishing
    }

    /// Called on the main actor.
    var onPhase: (@MainActor (Phase) -> Void)?
    var onBodySeen: (@MainActor (Bool) -> Void)?
    var onFinished: (@MainActor (URL?) -> Void)?

    let session = AVCaptureSession()

    // Tuning
    static let detectIntervalMs = 200          // ~5 body checks per second
    static let startAfterMs = 600              // body seen this long → start recording
    static let stopAfterMs = 2500              // body gone this long → stop
    static let maxDurationMs = 180_000         // never record more than 3 minutes

    // Everything below is only touched on [queue]
    private let queue = DispatchQueue(label: "sendbeta.tripod")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var autoMode = false
    private var phase: Phase = .setup
    private var lastDetect = CMTime.zero
    private var bodySince: CMTime?
    private var lastBodySeen: CMTime?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var startTime: CMTime?
    private var lastVideoTime: CMTime = .zero
    private var outputURL: URL?
    private let bodyRequest = VNDetectHumanBodyPoseRequest()

    // MARK: Setup

    func configure() {
        queue.async { [self] in
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: camera) else {
                publish(.unavailable("No camera here (simulator?). Tripod mode needs a real iPhone."))
                return
            }
            session.beginConfiguration()
            session.sessionPreset = .hd1920x1080
            if session.canAddInput(input) { session.addInput(input) }
            if let mic = AVCaptureDevice.default(for: .audio), let micInput = try? AVCaptureDeviceInput(device: mic),
               session.canAddInput(micInput) {
                session.addInput(micInput)
                if session.canAddOutput(audioOutput) {
                    session.addOutput(audioOutput)
                    audioOutput.setSampleBufferDelegate(self, queue: queue)
                }
            }
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
            videoOutput.setSampleBufferDelegate(self, queue: queue)
            if let connection = videoOutput.connection(with: .video) {
                // Portrait frames, so the saved video is upright like the camera app's
                if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
                if connection.isVideoStabilizationSupported { connection.preferredVideoStabilizationMode = .standard }
            }
            session.commitConfiguration()
            session.startRunning()
            publish(.idle)
        }
    }

    func stopSession() {
        queue.async { [self] in
            if writer != nil { finishRecording() }
            session.stopRunning()
        }
    }

    // MARK: Controls

    /// Auto mode: a short countdown (time to walk over and chalk up), then watch for a climber.
    func arm(countdown: Int = 5) {
        queue.async { [self] in
            guard writer == nil else { return }
            autoMode = true
            bodySince = nil
            countdownTick(countdown)
        }
    }

    private func countdownTick(_ left: Int) {
        guard autoMode, writer == nil else { return }
        if left <= 0 {
            publish(.watching)
            return
        }
        publish(.arming(left))
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.countdownTick(left - 1) }
    }

    func disarm() {
        queue.async { [self] in
            autoMode = false
            if writer == nil { publish(.idle) }
        }
    }

    /// Manual record / stop (works with or without auto mode).
    func toggleManual() {
        queue.async { [self] in
            if writer != nil {
                autoMode = false
                finishRecording()
            } else {
                startRecording(at: lastVideoTime)
            }
        }
    }

    // MARK: Frames

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            if let audioInput, startTime != nil, audioInput.isReadyForMoreMediaData { audioInput.append(sampleBuffer) }
            return
        }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        lastVideoTime = time

        if let videoInput, writer?.status == .writing {
            if startTime == nil {
                writer?.startSession(atSourceTime: time)
                startTime = time
            }
            if videoInput.isReadyForMoreMediaData { videoInput.append(sampleBuffer) }
            if let startTime, ms(time - startTime) >= Self.maxDurationMs { finishRecording() }
        }

        guard ms(time - lastDetect) >= Self.detectIntervalMs,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastDetect = time
        let seen = detectBody(pixels)
        Task { @MainActor [onBodySeen] in onBodySeen?(seen) }
        if seen {
            lastBodySeen = time
            if bodySince == nil { bodySince = time }
        } else {
            bodySince = nil
        }

        guard autoMode else { return }
        switch phase {
        case .watching:
            if let since = bodySince, ms(time - since) >= Self.startAfterMs { startRecording(at: time) }
        case .recording:
            let gone = lastBodySeen.map { ms(time - $0) } ?? Int.max
            if gone >= Self.stopAfterMs { finishRecording() }
        default:
            break
        }
    }

    private func detectBody(_ pixels: CVPixelBuffer) -> Bool {
        // Frames are already rotated to portrait by the connection
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
        guard (try? handler.perform([bodyRequest])) != nil,
              let observations = bodyRequest.results else { return false }
        return observations.contains { obs in
            let points = (try? obs.recognizedPoints(.all)) ?? [:]
            return points.values.filter { $0.confidence > 0.3 }.count >= 6
        }
    }

    // MARK: Writing

    private func startRecording(at time: CMTime) {
        guard writer == nil else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tripod_\(Int(Date().timeIntervalSince1970)).mov")
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return }
        let settings = videoOutput.recommendedVideoSettingsForAssetWriter(writingTo: .mov)
            ?? [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1080, AVVideoHeightKey: 1920]
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        video.expectsMediaDataInRealTime = true
        if writer.canAdd(video) { writer.add(video) }
        if let audioSettings = audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mov) {
            let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            audio.expectsMediaDataInRealTime = true
            if writer.canAdd(audio) {
                writer.add(audio)
                audioInput = audio
            }
        }
        guard writer.startWriting() else { return }
        self.writer = writer
        videoInput = video
        startTime = nil
        outputURL = url
        lastBodySeen = time
        publish(.recording(Date()))
        Task { @MainActor in UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    private func finishRecording() {
        guard let writer, let url = outputURL else { return }
        publish(.finishing)
        let hadFrames = startTime != nil
        videoInput?.markAsFinished()
        audioInput?.markAsFinished()
        self.writer = nil
        videoInput = nil
        audioInput = nil
        startTime = nil
        outputURL = nil
        autoMode = false
        writer.finishWriting { [weak self] in
            let ok = writer.status == .completed && hadFrames
            if !ok { try? FileManager.default.removeItem(at: url) }
            Task { @MainActor [weak self] in self?.onFinished?(ok ? url : nil) }
        }
    }

    // MARK: Helpers

    private func publish(_ phase: Phase) {
        self.phase = phase
        Task { @MainActor [onPhase] in onPhase?(phase) }
    }

    private func ms(_ t: CMTime) -> Int {
        let s = t.seconds
        return s.isFinite ? Int(s * 1000) : 0
    }
}
