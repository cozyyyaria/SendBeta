import UIKit
import SwiftData

/// Writes that touch both the database and files on disk (the Android SendBetaRepository).
@MainActor
enum DataStore {

    /// Deletes a route and its attempts, with an Undo snackbar. Their video and photo files are
    /// only removed from disk once the snackbar has gone, so Undo can bring everything back.
    static func delete(_ route: Route, in ctx: ModelContext) {
        let snapshot = RouteSnapshot(route)
        let gym = route.gym
        for attempt in route.attempts { ctx.delete(attempt) }
        ctx.delete(route)
        try? ctx.save()
        Toast.undo("Deleted \(snapshot.name)", undo: {
            snapshot.restore(gym: gym, in: ctx)
        }, onExpire: {
            snapshot.deleteFiles()
        })
    }

    /// Same as [delete], a moment later: lets a sheet or screen that still shows the route close first.
    static func deleteSoon(_ route: Route, in ctx: ModelContext) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            delete(route, in: ctx)
        }
    }

    /// Deletes one attempt, with an Undo snackbar (the video is removed once it has gone).
    static func delete(_ attempt: Attempt, in ctx: ModelContext) {
        let snapshot = AttemptSnapshot(attempt)
        let route = attempt.route
        ctx.delete(attempt)
        try? ctx.save()
        Toast.undo("Attempt deleted", undo: {
            guard let route, !route.isDeleted else { return }
            snapshot.restore(on: route, in: ctx)
            try? ctx.save()
        }, onExpire: {
            MediaFiles.deleteVideo(snapshot.videoFileName)
        })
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

/// Everything needed to bring back a deleted attempt.
/// (Keep in step with Attempt's stored properties.)
struct AttemptSnapshot {
    let sent: Bool
    let note: String
    let durationMs: Int
    let videoFileName: String?
    let source: String
    let createdAt: Date
    let annotations: String?
    let highPoint: Double?
    let fallTimeMs: Int?
    let hipPath: String?
    let moveLinks: String?

    @MainActor
    init(_ a: Attempt) {
        sent = a.sent; note = a.note; durationMs = a.durationMs; videoFileName = a.videoFileName
        source = a.source; createdAt = a.createdAt; annotations = a.annotations
        highPoint = a.highPoint; fallTimeMs = a.fallTimeMs; hipPath = a.hipPath; moveLinks = a.moveLinks
    }

    @MainActor
    @discardableResult
    func restore(on route: Route, in ctx: ModelContext) -> Attempt {
        let a = Attempt(sent: sent, note: note, durationMs: durationMs, videoFileName: videoFileName,
                        source: source, createdAt: createdAt, annotations: annotations)
        ctx.insert(a)
        a.route = route
        a.highPoint = highPoint
        a.fallTimeMs = fallTimeMs
        a.hipPath = hipPath
        a.moveLinks = moveLinks
        return a
    }
}

/// Everything needed to bring back a deleted route with its attempts.
struct RouteSnapshot {
    let name: String
    let grade: String
    let tags: String
    let rating: Int
    let notes: String
    let createdAt: Date
    let photoFileName: String?
    let photoMarks: String?
    let attempts: [AttemptSnapshot]

    @MainActor
    init(_ r: Route) {
        name = r.name; grade = r.grade; tags = r.tags; rating = r.rating; notes = r.notes
        createdAt = r.createdAt; photoFileName = r.photoFileName; photoMarks = r.photoMarks
        attempts = r.attempts.map(AttemptSnapshot.init)
    }

    @MainActor
    func restore(gym: Gym?, in ctx: ModelContext) {
        let r = Route(name: name, gym: nil, grade: grade, tags: tags, rating: rating, notes: notes, createdAt: createdAt)
        ctx.insert(r)
        if let gym, !gym.isDeleted { r.gym = gym }
        r.photoFileName = photoFileName
        r.photoMarks = photoMarks
        for a in attempts { a.restore(on: r, in: ctx) }
        try? ctx.save()
    }

    func deleteFiles() {
        for a in attempts { MediaFiles.deleteVideo(a.videoFileName) }
        MediaFiles.deletePhoto(photoFileName)
    }
}
