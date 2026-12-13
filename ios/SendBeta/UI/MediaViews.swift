import SwiftUI
import PhotosUI
import AVFoundation
import UIKit
import UniformTypeIdentifiers
import CoreTransferable

// MARK: - Video from the photo library

/// A video picked with PhotosPicker, copied to a temporary file we own.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("import_\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

extension PickedMovie {
    /// Imports a video from Photos and reports progress (0…1) along the way: long clips and
    /// videos still in iCloud can take a while. Returns nil if it couldn't be read.
    @MainActor
    static func load(_ item: PhotosPickerItem, progress: @escaping @MainActor (Double) -> Void) async -> URL? {
        let done = ImportFlag()
        return await withCheckedContinuation { continuation in
            let transfer = item.loadTransferable(type: PickedMovie.self) { result in
                let url: URL?
                switch result {
                case .success(let movie): url = movie?.url
                case .failure: url = nil
                }
                Task { @MainActor in
                    done.finished = true
                    progress(1)
                    continuation.resume(returning: url)
                }
            }
            // Progress has no async stream: read it a few times a second until done
            Task { @MainActor in
                while !done.finished {
                    progress(min(max(transfer.fractionCompleted, 0), 0.99))
                    try? await Task.sleep(for: .milliseconds(120))
                }
            }
        }
    }
}

/// Set once an import has finished (a class, so the completion handler can flip it).
@MainActor
private final class ImportFlag {
    var finished = false
}

/// Bar with a title and percentage, used while importing and analysing videos.
struct LabeledProgressBar: View {
    let title: String
    let value: Double
    var dark = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Int(value * 100))%").font(.subheadline.weight(.bold).monospacedDigit())
            }
            .foregroundStyle(dark ? Color.white : Color.ink)
            ProgressView(value: value)
                .tint(.lime)
                .scaleEffect(x: 1, y: 1.6, anchor: .center)
                .animation(.easeOut(duration: 0.2), value: value)
        }
    }
}

// MARK: - Camera (photo or video)

/// The system camera. Records up to 60 s of video, or takes a photo.
struct CameraPicker: UIViewControllerRepresentable {
    enum Mode { case photo, video }

    let mode: Mode
    var onPhoto: (UIImage) -> Void = { _ in }
    var onVideo: (URL) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        if mode == .video {
            picker.mediaTypes = [UTType.movie.identifier]
            picker.cameraCaptureMode = .video
            picker.videoMaximumDuration = 60 // keep attempts short
            picker.videoQuality = .typeHigh
        } else {
            picker.mediaTypes = [UTType.image.identifier]
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL {
                // The camera's file can be removed once the picker closes: keep our own copy
                let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("record_\(UUID().uuidString).\(ext)")
                let kept = (try? FileManager.default.copyItem(at: url, to: copy)) != nil ? copy : url
                parent.onVideo(kept)
            } else if let image = info[.originalImage] as? UIImage {
                parent.onPhoto(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Video player surface (no system controls, so the overlay can take taps)

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        if uiView.playerLayer.player !== player { uiView.playerLayer.player = player }
    }

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

// MARK: - Thumbnails

/// Preview frames for saved attempt videos. A frame is pulled from the video once, then kept
/// in memory and as a small JPEG in Caches, so lists show it instantly next time.
actor ThumbnailCache {
    static let shared = ThumbnailCache()

    private let memory = NSCache<NSString, UIImage>()

    private var diskDir: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func thumbnail(for fileName: String?) async -> UIImage? {
        guard let fileName, let url = MediaFiles.videoURL(fileName) else { return nil }
        let key = fileName as NSString
        if let image = memory.object(forKey: key) { return image }

        let diskFile = diskDir.appendingPathComponent(fileName + ".jpg")
        if let data = try? Data(contentsOf: diskFile), let image = UIImage(data: data) {
            memory.setObject(image, forKey: key)
            return image
        }

        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        let duration = (try? await asset.load(.duration))?.seconds ?? 0
        // 1 s in: past any black first frame (or the middle of a very short clip)
        let at = (duration > 0 && duration < 2) ? duration / 2 : 1
        guard let cg = try? await generator.image(at: CMTime(seconds: at, preferredTimescale: 600)).image else {
            return nil
        }
        let image = UIImage(cgImage: cg)
        memory.setObject(image, forKey: key)
        try? image.jpegData(compressionQuality: 0.85)?.write(to: diskFile)
        return image
    }
}

/// Shows an attempt video's preview frame; clear while loading or when there is no video.
struct VideoThumbnail: View {
    let fileName: String?
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: fileName) {
                image = await ThumbnailCache.shared.thumbnail(for: fileName)
            }
    }
}

/// A route's reference photo, small (lists).
struct RoutePhotoThumb: View {
    let fileName: String?
    var maxPixel: CGFloat = 200
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: fileName) {
                image = await MediaFiles.loadPhoto(fileName, maxPixel: maxPixel)
            }
    }
}
