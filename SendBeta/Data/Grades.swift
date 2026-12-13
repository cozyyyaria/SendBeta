import SwiftUI
import UIKit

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
        var uiColor: UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        /// Perceived brightness 0…1, to pick dark or white text on this colour.
        var luminance: Double {
            let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
            return 0.299 * r + 0.587 * g + 0.114 * b
        }
        var isLight: Bool { luminance > 0.6 }
        /// Text / icon colour that reads on top of this colour.
        var onColor: Color { isLight ? .ink : .white }
        /// Colour for icons drawn on a white background (very light colours would vanish).
        var tintOnWhite: Color { luminance > 0.75 ? .ink : color }

        /// A filled circle in this colour that keeps its colour inside pickers and menus
        /// (SF Symbols there are drawn in one colour, so a "yellow" circle would show black).
        var swatch: UIImage {
            let size = CGSize(width: 18, height: 18)
            return UIGraphicsImageRenderer(size: size).image { ctx in
                let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
                uiColor.setFill()
                ctx.cgContext.fillEllipse(in: rect)
                UIColor.black.withAlphaComponent(0.3).setStroke()
                ctx.cgContext.setLineWidth(1)
                ctx.cgContext.strokeEllipse(in: rect)
            }.withRenderingMode(.alwaysOriginal)
        }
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

extension Route {
    /// Background colour for this route: its circuit colour, or the V-grade colour bucket.
    var fillColor: Color { Grades.circuit(grade)?.color ?? RouteStyle.fill(color) }
    /// Icon colour on a white background.
    var tintColor: Color { Grades.circuit(grade)?.tintOnWhite ?? RouteStyle.tint(color) }
}
