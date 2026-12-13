import Foundation

/// Links between the numbered moves on a route photo and moments in an attempt's video:
/// route-photo mark id → video time (ms). Stored on the attempt as JSON {"12": 4300, …}.
enum MoveLinks {
    static func toJSON(_ links: [Int: Int]) -> String? {
        guard !links.isEmpty else { return nil }
        let stringKeys = Dictionary(uniqueKeysWithValues: links.map { (String($0.key), $0.value) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(stringKeys) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func fromJSON(_ json: String?) -> [Int: Int] {
        guard let json, let data = json.data(using: .utf8),
              let raw = try? JSONDecoder().decode([String: Int].self, from: data) else { return [:] }
        var out: [Int: Int] = [:]
        for (key, value) in raw { if let id = Int(key) { out[id] = value } }
        return out
    }

    /// Only links whose move still exists on the photo (moves can be deleted or the photo replaced).
    static func valid(_ links: [Int: Int], marks: [RouteMark]) -> [Int: Int] {
        let moveIDs = Set(marks.filter { $0.kind.isMove }.map(\.id))
        return links.filter { moveIDs.contains($0.key) }
    }
}

/// A numbered move on the route photo, as shown in the analyzer.
struct RouteMove: Identifiable, Equatable {
    let id: Int        // RouteMark id
    let number: Int
    let kind: RouteMarkKind

    static func moves(of route: Route?) -> [RouteMove] {
        guard let route, route.photoFileName != nil else { return [] }
        let marks = RouteMarks.fromJSON(route.photoMarks)
        let numbers = RouteMarks.moveNumbers(marks)
        return marks.compactMap { m in numbers[m.id].map { RouteMove(id: m.id, number: $0, kind: m.kind) } }
    }
}
