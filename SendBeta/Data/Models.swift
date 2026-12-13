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

    /// Routes set at this gym. Removing a gym keeps its routes (they show "Other gym").
    @Relationship(deleteRule: .nullify, inverse: \Route.gym)
    var routes: [Route] = []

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
        Gym.hours(weekday: weekday, overrides: dayOverrides,
                  weekdayHours: (weekdayOpen, weekdayClose), weekendHours: (weekendOpen, weekendClose))
    }

    /// Pure version of [hours] (unit tested): an override for the day wins, then weekend vs weekday.
    static func hours(weekday: Int, overrides: String,
                      weekdayHours: (Double, Double), weekendHours: (Double, Double)) -> (open: Double, close: Double) {
        for entry in overrides.split(separator: ";") where !entry.isEmpty {
            let parts = entry.split(separator: ":")
            guard parts.count == 2, Int(parts[0].trimmingCharacters(in: .whitespaces)) == weekday else { continue }
            let range = parts[1].split(separator: "-").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if range.count == 2 { return (range[0], range[1]) }
        }
        let hours = (weekday == 1 || weekday == 7) ? weekendHours : weekdayHours
        return (hours.0, hours.1)
    }
}

/// A boulder problem / route the user is projecting.
@Model
final class Route {
    var name: String
    /// The gym this route is at (a real link, not its display name, so renaming a gym is safe).
    var gym: Gym?
    var grade: String          // "V0" … "V10", or a gym circuit colour such as "Yellow" (see Grades)
    var tags: String           // comma separated, e.g. "Overhang,Dynamic"
    var rating: Int            // 1–5 stars
    var notes: String
    var createdAt: Date
    /// Reference photo of the wall (a copy in app storage) and the beta marked on it, as JSON.
    var photoFileName: String?
    var photoMarks: String?

    /// Deleting a route deletes its attempts.
    @Relationship(deleteRule: .cascade, inverse: \Attempt.route)
    var attempts: [Attempt] = []

    init(name: String, gym: Gym?, grade: String, tags: String, rating: Int, notes: String,
         createdAt: Date = .now) {
        self.name = name
        self.gym = gym
        self.grade = grade
        self.tags = tags
        self.rating = rating
        self.notes = notes
        self.createdAt = createdAt
    }

    /// e.g. "Joe Rockhead's · Liberty Village".
    var gymLabel: String { gym?.label ?? "Other gym" }

    /// Colour bucket, always derived from the grade so it can't drift out of sync.
    var color: String { Route.colorForGrade(grade) }

    var tagList: [String] {
        tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var gradeNumber: Int { Route.gradeNumber(grade) }

    /// Sent at least once = no longer a project.
    var isSent: Bool { attempts.contains { $0.sent } }

    /// Newest first.
    var sortedAttempts: [Attempt] { attempts.sorted { $0.createdAt > $1.createdAt } }

    /// Approximate V number (circuit colours map to their middle V grade, see Grades).
    static func gradeNumber(_ grade: String) -> Int { Grades.bucket(grade) }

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
    /// From the pose analysis: highest hand position as a share of the frame height (0…1),
    /// and when the climber came off (nil = no fall found). nil highPoint = not analysed yet.
    var highPoint: Double?
    var fallTimeMs: Int?
    /// Hip path over time as compact JSON (see HipTrack), used to compare attempts.
    var hipPath: String?
    /// Route-photo move → moment in this video (see MoveLinks).
    var moveLinks: String?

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

// MARK: - Schema versions
//
// The store is versioned so a model change can never silently wipe people's data: SwiftData
// refuses to open a store it can't migrate (the app then shows an error instead of deleting).
//
// To change a model later:
//   1. Copy today's models into `enum SendBetaSchemaV1` (nested @Model classes) so V1 stays frozen.
//   2. Add `SendBetaSchemaV2` with the new shape and a `MigrationStage` (.lightweight for added
//      optional properties, .custom when data has to be transformed) to `SendBetaMigrationPlan`.
//   3. Add a migration test in SendBetaTests that opens a V1 store with the plan.
enum SendBetaSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [Gym.self, Route.self, Attempt.self] }
}

enum SendBetaMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SendBetaSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

enum SendBetaStore {
    static var schema: Schema { Schema(versionedSchema: SendBetaSchemaV1.self) }

    /// The app's container. Throws (it never deletes) if the store can't be opened or migrated.
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, migrationPlan: SendBetaMigrationPlan.self, configurations: config)
    }
}
