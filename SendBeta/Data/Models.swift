import Foundation
import SwiftData

// SwiftData versions of the Android Room entities (Gym, Route, Attempt).
// Files (videos, route photos) are stored by file name only, because the app's
// container path on iOS changes between installs and updates.

/// A climbing gym in Toronto (reference data from torontoclimbs.ca, seeded on first launch).
/// Hours use a 24h clock as decimals (7.5 = 7:30 AM, 23.0 = 11 PM).
@Model
final class Gym {
    var sortOrder: Int
    var name: String
    var chipLabel: String
    var area: String
    var address: String
    var lat: Double
    var lon: Double
    var types: String
    var dayPass: String
    var weekdayOpen: Double
    var weekdayClose: Double
    var weekendOpen: Double
    var weekendClose: Double
    /// Days with different hours, e.g. "3:7.0-23.0;5:7.0-23.0" (weekday numbers: 1 = Sunday … 7 = Saturday).
    var dayOverrides: String

    init(sortOrder: Int, name: String, chipLabel: String, area: String, address: String,
         lat: Double, lon: Double, types: String, dayPass: String,
         weekdayOpen: Double, weekdayClose: Double, weekendOpen: Double, weekendClose: Double,
         dayOverrides: String = "") {
        self.sortOrder = sortOrder
        self.name = name
        self.chipLabel = chipLabel
        self.area = area
        self.address = address
        self.lat = lat
        self.lon = lon
        self.types = types
        self.dayPass = dayPass
        self.weekdayOpen = weekdayOpen
        self.weekdayClose = weekdayClose
        self.weekendOpen = weekendOpen
        self.weekendClose = weekendClose
        self.dayOverrides = dayOverrides
    }

    /// Label used on routes, e.g. "Joe Rockhead's · Liberty Village".
    var label: String { "\(name) · \(area)" }

    /// Opening hours (open, close) for a Calendar weekday (1 = Sunday … 7 = Saturday).
    func hours(weekday: Int) -> (open: Double, close: Double) {
        for entry in dayOverrides.split(separator: ";") where !entry.isEmpty {
            let parts = entry.split(separator: ":")
            guard parts.count == 2, Int(parts[0]) == weekday else { continue }
            let range = parts[1].split(separator: "-").compactMap { Double($0) }
            if range.count == 2 { return (range[0], range[1]) }
        }
        return (weekday == 1 || weekday == 7) ? (weekendOpen, weekendClose) : (weekdayOpen, weekdayClose)
    }
}

/// A boulder problem / route the user is projecting.
@Model
final class Route {
    var name: String
    var gymLabel: String
    var grade: String          // "V0" … "V10"
    var tags: String           // comma separated, e.g. "Overhang,Dynamic"
    var color: String          // "coral" | "lime" | "blue" | "violet"
    var rating: Int            // 1–5 stars
    var notes: String
    var createdAt: Date
    /// Reference photo of the wall (a copy in app storage) and the beta marked on it, as JSON.
    var photoFileName: String?
    var photoMarks: String?

    /// Deleting a route deletes its attempts.
    @Relationship(deleteRule: .cascade, inverse: \Attempt.route)
    var attempts: [Attempt] = []

    init(name: String, gymLabel: String, grade: String, tags: String, rating: Int, notes: String,
         createdAt: Date = .now) {
        self.name = name
        self.gymLabel = gymLabel
        self.grade = grade
        self.tags = tags
        self.color = Route.colorForGrade(grade)
        self.rating = rating
        self.notes = notes
        self.createdAt = createdAt
    }

    var tagList: [String] {
        tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var gradeNumber: Int { Route.gradeNumber(grade) }

    /// Sent at least once = no longer a project.
    var isSent: Bool { attempts.contains { $0.sent } }

    /// Newest first.
    var sortedAttempts: [Attempt] { attempts.sorted { $0.createdAt > $1.createdAt } }

    static func gradeNumber(_ grade: String) -> Int {
        Int(grade.replacingOccurrences(of: "V", with: "")) ?? 0
    }

    /// Colour bucket for a grade so the list is easy to scan.
    static func colorForGrade(_ grade: String) -> String {
        switch gradeNumber(grade) {
        case 0...3: return "violet"
        case 4: return "lime"
        case 5: return "coral"
        default: return "blue"
        }
    }
}

/// One recorded/imported/logged attempt on a route.
@Model
final class Attempt {
    var route: Route?
    var sent: Bool
    var note: String
    var durationMs: Int
    /// Copy of the video inside the app's Documents/videos folder.
    var videoFileName: String?
    var source: String         // "Imported video" | "Recorded attempt" | "Logged"
    var createdAt: Date
    /// Markers placed on the video (type, position, time, note), stored as JSON text.
    var annotations: String?

    init(sent: Bool, note: String, durationMs: Int, videoFileName: String?, source: String,
         createdAt: Date = .now, annotations: String? = nil) {
        self.sent = sent
        self.note = note
        self.durationMs = durationMs
        self.videoFileName = videoFileName
        self.source = source
        self.createdAt = createdAt
        self.annotations = annotations
    }
}
