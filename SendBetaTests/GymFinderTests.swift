import XCTest
@testable import SendBeta

final class GymFinderTests: XCTestCase {

    func testKeepsClimbingGymNames() {
        for name in ["Basecamp Climbing", "Joe Rockhead's", "The Rock Oasis", "Boulderz Etobicoke",
                     "Hub Climbing", "Allez Up Bouldering", "Vertical Endeavors", "Bloc Shop"] {
            XCTAssertTrue(GymFinder.looksLikeClimbing(name), name)
        }
    }

    func testDropsOtherGyms() {
        for name in ["GoodLife Fitness", "Planet Fitness", "YMCA", "Orangetheory"] {
            XCTAssertFalse(GymFinder.looksLikeClimbing(name), name)
        }
    }

    func testGymFromSearchHasNoHoursAndCountsAsUserAdded() {
        let found = FoundGym(id: "x", name: "A Very Long Climbing Gym Name", coordinate: .init(latitude: 45, longitude: -75),
                             address: "1 Main St, Ottawa", area: "Centretown", phone: nil, url: nil)
        let gym = Gym(found: found, sortOrder: Gym.userAddedSortStart)
        XCTAssertFalse(gym.hoursKnown)
        XCTAssertTrue(gym.isUserAdded)
        XCTAssertEqual(gym.area, "Centretown")
        XCTAssertLessThanOrEqual(gym.chipLabel.count, 16)
        XCTAssertEqual(gym.dayPass, "")
    }
}
