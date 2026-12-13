import XCTest
@testable import SendBeta

final class GradesTests: XCTestCase {

    func testVScale() {
        XCTAssertEqual(Grades.approxV("V0"), 0)
        XCTAssertEqual(Grades.approxV("V7"), 7)
        XCTAssertEqual(Grades.scale(of: "V4"), .vScale)
        XCTAssertNil(Grades.circuit("V4"))
        XCTAssertEqual(Route.gradeNumber("V10"), 10)
    }

    func testCircuitColoursMapToApproximateV() {
        XCTAssertEqual(Grades.scale(of: "Blue"), .circuit)
        XCTAssertEqual(Grades.approxV("Blue"), 2.5)
        XCTAssertEqual(Grades.bucket("Blue"), 2)
        XCTAssertEqual(Grades.circuit("  yellow ")?.name, "Yellow", "case and spaces don't matter")
        XCTAssertEqual(Grades.longLabel("Black"), "Black (≈V5–7)")
        XCTAssertEqual(Grades.longLabel("V3"), "V3")
    }

    func testCircuitsAreOrderedEasiestFirst() {
        let values = Grades.circuits.map(\.approxV)
        XCTAssertEqual(values, values.sorted())
    }

    func testMixedSortingAndColourBuckets() {
        let sorted = ["V5", "Yellow", "V1", "Purple"].sorted { Grades.approxV($0) < Grades.approxV($1) }
        XCTAssertEqual(sorted, ["Yellow", "V1", "Purple", "V5"])
        XCTAssertEqual(Route.colorForGrade("Purple"), "lime")
        XCTAssertEqual(Route.colorForGrade("Pink"), "blue")
    }

    func testUnknownGradeIsTreatedAsV0() {
        XCTAssertEqual(Grades.approxV("6a+"), 0)
    }
}
