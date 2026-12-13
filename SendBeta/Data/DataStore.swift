import UIKit
import SwiftData

/// Writes that touch both the database and files on disk (the Android SendBetaRepository).
@MainActor
enum DataStore {

    /// Deletes a route, its attempts and every file they saved.
    static func delete(_ route: Route, in ctx: ModelContext) {
        for attempt in route.attempts {
            MediaFiles.deleteVideo(attempt.videoFileName)
            ctx.delete(attempt)
        }
        MediaFiles.deletePhoto(route.photoFileName)
        ctx.delete(route)
        try? ctx.save()
    }

    /// Same as [delete], a moment later: lets a sheet or screen that still shows the route close first.
    static func deleteSoon(_ route: Route, in ctx: ModelContext) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            delete(route, in: ctx)
        }
    }

    static func delete(_ attempt: Attempt, in ctx: ModelContext) {
        MediaFiles.deleteVideo(attempt.videoFileName)
        ctx.delete(attempt)
        try? ctx.save()
    }

    @discardableResult
    static func logAttempt(on route: Route, sent: Bool, note: String, durationMs: Int = 0,
                           videoFileName: String? = nil, source: String = "Logged",
                           annotations: String? = nil, in ctx: ModelContext) -> Attempt {
        let attempt = Attempt(sent: sent, note: note, durationMs: durationMs, videoFileName: videoFileName,
                              source: source, annotations: annotations)
        ctx.insert(attempt)
        attempt.route = route
        try? ctx.save()
        return attempt
    }

    /// Saves [image] as the route's photo. Markers placed on a previous photo are cleared.
    static func setPhoto(_ image: UIImage, on route: Route, in ctx: ModelContext) async -> Bool {
        let name = await Task.detached(priority: .userInitiated) { MediaFiles.storePhoto(image) }.value
        guard let name else { return false }
        let old = route.photoFileName
        route.photoFileName = name
        route.photoMarks = nil
        try? ctx.save()
        if let old, old != name { MediaFiles.deletePhoto(old) }
        return true
    }

    static func removePhoto(from route: Route, in ctx: ModelContext) {
        let old = route.photoFileName
        route.photoFileName = nil
        route.photoMarks = nil
        try? ctx.save()
        MediaFiles.deletePhoto(old)
    }
}
