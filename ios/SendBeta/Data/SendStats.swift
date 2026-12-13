import Foundation

/// How long a route took: attempts and climbing days until the first send, and whether it was a flash.
struct SendStats: Equatable {
    /// Attempts up to and including the first send (all attempts if not sent yet).
    let attempts: Int
    /// Different days those attempts were on.
    let sessions: Int
    /// 1-based number of the sending attempt, nil if not sent yet.
    let sentOnAttempt: Int?

    var isSent: Bool { sentOnAttempt != nil }
    /// Sent first go.
    var isFlash: Bool { sentOnAttempt == 1 }

    /// [log]: every attempt's time and whether it was a send, in any order.
    init(log: [(date: Date, sent: Bool)], calendar: Calendar = .current) {
        let ordered = log.sorted { $0.date < $1.date }
        let sendIndex = ordered.firstIndex { $0.sent }
        let counted = sendIndex.map { Array(ordered[...$0]) } ?? ordered
        attempts = counted.count
        sessions = Set(counted.map { calendar.startOfDay(for: $0.date) }).count
        sentOnAttempt = sendIndex.map { $0 + 1 }
    }

    /// "Flash ⚡", "Sent on attempt 7 · 3 sessions", "4 attempts · 2 sessions so far".
    var headline: String {
        if isFlash { return "Flashed: sent first go ⚡" }
        let sessionText = sessions == 1 ? "1 session" : "\(sessions) sessions"
        if let n = sentOnAttempt { return "Sent on attempt \(n) · \(sessionText)" }
        if attempts == 0 { return "No attempts yet" }
        return "\(attempts) \(attempts == 1 ? "attempt" : "attempts") · \(sessionText) so far"
    }

    /// Short form for list rows: "Flash", "Sent · 7 tries", "4 tries".
    var shortLabel: String? {
        if isFlash { return "⚡ Flash" }
        if let n = sentOnAttempt { return "Sent · \(n) \(n == 1 ? "try" : "tries")" }
        return attempts == 0 ? nil : "\(attempts) \(attempts == 1 ? "try" : "tries")"
    }
}

extension Route {
    var sendStats: SendStats { SendStats(log: attempts.map { (date: $0.createdAt, sent: $0.sent) }) }
}
