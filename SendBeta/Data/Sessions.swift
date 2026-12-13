import Foundation

/// A climbing session: every attempt at one gym on one day.
struct ClimbSession: Identifiable, Equatable {
    struct Item: Equatable {
        let date: Date
        let gymKey: String      // stable key for the gym ("" = other gym)
        let gymName: String
        let routeKey: String
        let grade: String
        let sent: Bool
        /// The first send of that route (counts towards "new sends").
        let firstSend: Bool
    }

    let day: Date               // start of the day
    let gymKey: String
    let gymName: String
    let items: [Item]           // oldest first

    var id: String { "\(gymKey)|\(day.timeIntervalSince1970)" }
    var attempts: Int { items.count }
    var sends: Int { items.filter(\.sent).count }
    var newSends: Int { items.filter(\.firstSend).count }
    var routes: Int { Set(items.map(\.routeKey)).count }
    /// Hardest grade sent this session (by approximate V).
    var hardestSend: String? { items.filter(\.sent).map(\.grade).max { Grades.approxV($0) < Grades.approxV($1) } }
    var start: Date { items.first?.date ?? day }
    var end: Date { items.last?.date ?? day }

    var summary: String {
        var parts = ["\(attempts) \(attempts == 1 ? "attempt" : "attempts")",
                     "\(sends) \(sends == 1 ? "send" : "sends")"]
        if let hardestSend { parts.append("best \(hardestSend)") }
        return parts.joined(separator: " · ")
    }

    /// Groups attempts by day and gym, newest session first.
    static func group(_ items: [Item], calendar: Calendar = .current) -> [ClimbSession] {
        let grouped = Dictionary(grouping: items) { item in
            "\(item.gymKey)|\(calendar.startOfDay(for: item.date).timeIntervalSince1970)"
        }
        return grouped.values.compactMap { group -> ClimbSession? in
            let ordered = group.sorted { $0.date < $1.date }
            guard let first = ordered.first else { return nil }
            return ClimbSession(day: calendar.startOfDay(for: first.date), gymKey: first.gymKey,
                                gymName: first.gymName, items: ordered)
        }
        .sorted { $0.start > $1.start }
    }
}

/// Grade pyramid: routes sent per grade (each route counted once, at its first send),
/// plus routes still being projected at each grade.
struct GradePyramid: Equatable {
    struct Level: Identifiable, Equatable {
        let v: Int
        let sent: Int
        let projects: Int
        var id: Int { v }
        var label: String { "V\(v)" }
    }

    let levels: [Level]         // easiest first, only from the easiest to the hardest grade with data

    /// [routes]: each route's grade and whether it has been sent.
    init(routes: [(grade: String, sent: Bool, tried: Bool)]) {
        var sent: [Int: Int] = [:], projects: [Int: Int] = [:]
        for r in routes {
            let v = Grades.bucket(r.grade)
            if r.sent { sent[v, default: 0] += 1 } else if r.tried { projects[v, default: 0] += 1 }
        }
        let used = Set(sent.keys).union(projects.keys)
        guard let low = used.min(), let high = used.max() else { levels = []; return }
        levels = (low...high).map { Level(v: $0, sent: sent[$0] ?? 0, projects: projects[$0] ?? 0) }
    }

    var isEmpty: Bool { levels.isEmpty }
    var maxCount: Int { levels.map { $0.sent + $0.projects }.max() ?? 0 }

    /// A healthy pyramid has more sends at each easier grade. Points out the first grade where it narrows too fast.
    var advice: String {
        let sentLevels = levels.filter { $0.sent > 0 }
        guard let top = sentLevels.last else { return "Send a route to start your pyramid." }
        let below = levels.first { $0.v == top.v - 1 }?.sent ?? 0
        if top.v > 0, below < top.sent * 2 {
            return "Tip: a few more V\(top.v - 1) sends will build a solid base under your V\(top.v)s."
        }
        return "Nice base! You're ready to push into V\(top.v + 1) projects."
    }
}
