import SwiftUI

/// Route grades: either the V-scale ("V0" … "V10") or a gym's colour circuit ("Yellow", "Blue"…).
/// Circuits cover a range of V grades, so each colour also has an approximate V value: that is
/// what sorting, "Top grade" and the grade chart use.
enum Grades {

    enum Scale: String, CaseIterable, Identifiable {
        case vScale = "V-scale", circuit = "Gym circuit"
        var id: String { rawValue }
    }

    struct Circuit: Identifiable {
        let name: String
        let lowV: Int
        let highV: Int
        let hex: UInt32
        var id: String { name }
        var color: Color { Color(hex: hex) }
        var approxV: Double { Double(lowV + highV) / 2 }
        var rangeLabel: String { lowV == highV ? "≈V\(lowV)" : "≈V\(lowV)–\(highV)" }
    }

    static let vGrades = (0...10).map { "V\($0)" }

    /// A typical colour circuit, easiest first (gyms vary, so the V ranges are approximate).
    static let circuits: [Circuit] = [
        Circuit(name: "White", lowV: 0, highV: 0, hex: 0xF2F2EE),
        Circuit(name: "Yellow", lowV: 0, highV: 1, hex: 0xF7D23E),
        Circuit(name: "Green", lowV: 1, highV: 2, hex: 0x46B36B),
        Circuit(name: "Blue", lowV: 2, highV: 3, hex: 0x3D8BFF),
        Circuit(name: "Red", lowV: 3, highV: 4, hex: 0xE5483F),
        Circuit(name: "Purple", lowV: 4, highV: 5, hex: 0x8A5CF6),
        Circuit(name: "Black", lowV: 5, highV: 7, hex: 0x1F1F1F),
        Circuit(name: "Pink", lowV: 7, highV: 10, hex: 0xFF6FB5),
    ]

    static func circuit(_ grade: String) -> Circuit? {
        circuits.first { $0.name.caseInsensitiveCompare(grade.trimmingCharacters(in: .whitespaces)) == .orderedSame }
    }

    static func scale(of grade: String) -> Scale { circuit(grade) == nil ? .vScale : .circuit }

    /// V value used for sorting and charts: the V number, or a circuit's middle V.
    static func approxV(_ grade: String) -> Double {
        if let c = circuit(grade) { return c.approxV }
        let digits = grade.uppercased().replacingOccurrences(of: "V", with: "").trimmingCharacters(in: .whitespaces)
        return Double(Int(digits) ?? 0)
    }

    /// Whole-number bucket (V0…V10) for charts and colour buckets.
    static func bucket(_ grade: String) -> Int { min(max(Int(approxV(grade).rounded(.down)), 0), 10) }

    /// "Yellow (≈V0–1)" for pickers and details, plain "V4" for the V-scale.
    static func longLabel(_ grade: String) -> String {
        guard let c = circuit(grade) else { return grade }
        return "\(c.name) (\(c.rangeLabel))"
    }
}
