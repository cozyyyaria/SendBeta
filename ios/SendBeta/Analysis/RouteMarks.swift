import SwiftUI

/// Kinds of marker on a route photo. Hand and foot marks are the moves: they're numbered in the
/// order they were placed (1, 2, 3…) and joined by a line, so the photo reads as a sequence.
enum RouteMarkKind: String, CaseIterable, Codable {
    case hand = "HAND", foot = "FOOT", start = "START", crux = "CRUX", top = "TOP", note = "NOTE"

    var label: String {
        switch self {
        case .hand: "Hand"
        case .foot: "Foot"
        case .start: "Start"
        case .crux: "Crux"
        case .top: "Top"
        case .note: "Note"
        }
    }

    var color: Color {
        switch self {
        case .hand: Color(hex: 0xD9FF52)
        case .foot: Color(hex: 0x79B9FF)
        case .start: Color(hex: 0x1A7F55)
        case .crux: Color(hex: 0xFF7F66)
        case .top: Color(hex: 0xEDAF27)
        case .note: Color(hex: 0x18201D)
        }
    }

    var isMove: Bool { self == .hand || self == .foot }
    var single: Bool { self == .start || self == .crux || self == .top }
}

/// One marker: what it is, where on the photo (fractions 0…1), and text for notes.
struct RouteMark: Identifiable, Hashable {
    let id: Int
    var kind: RouteMarkKind
    var point: NormPoint
    var text: String?
}

enum RouteMarks {

    /// Move number for each hand/foot mark, in placement order (other kinds get none).
    static func moveNumbers(_ marks: [RouteMark]) -> [Int: Int] {
        var n = 0
        var result: [Int: Int] = [:]
        for mark in marks where mark.kind.isMove {
            n += 1
            result[mark.id] = n
        }
        return result
    }

    private struct Stored: Codable {
        var id: Int
        var kind: String
        var x: Double
        var y: Double
        var text: String?
    }

    static func toJSON(_ list: [RouteMark]) -> String? {
        guard !list.isEmpty else { return nil }
        let stored = list.map { Stored(id: $0.id, kind: $0.kind.rawValue, x: $0.point.x, y: $0.point.y, text: $0.text) }
        guard let data = try? JSONEncoder().encode(stored) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func fromJSON(_ json: String?) -> [RouteMark] {
        guard let json, !json.isEmpty, let data = json.data(using: .utf8),
              let stored = try? JSONDecoder().decode([Stored].self, from: data) else { return [] }
        return stored.compactMap { s in
            guard let kind = RouteMarkKind(rawValue: s.kind) else { return nil }
            return RouteMark(id: s.id, kind: kind, point: NormPoint(x: s.x, y: s.y), text: s.text)
        }
    }
}
