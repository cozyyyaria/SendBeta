import Foundation
import SwiftData

/// Starter data inserted the first time the app runs (same as the Android SeedData):
///  - all 12 open climbing gyms in the City of Toronto (source: torontoclimbs.ca)
///  - 4 sample routes and a few attempts so the app isn't empty on first launch
enum SeedData {

    @MainActor
    static func seedIfNeeded(_ ctx: ModelContext) {
        let count = (try? ctx.fetchCount(FetchDescriptor<Gym>())) ?? 0
        guard count == 0 else { return }

        let gyms = makeGyms()
        for gym in gyms { ctx.insert(gym) }
        func gym(_ name: String) -> Gym? { gyms.first { $0.name == name } }

        let day: TimeInterval = 24 * 60 * 60
        let now = Date()

        let pink = route(ctx, "The Pink Arête", gym("The Rock Oasis"), "V5", "Arête,Balance", 4,
                         "Keep the left hip glued in through the arête. Trust the right toe, then drive through the heel before reaching.",
                         now - 20 * day)
        let dyno = route(ctx, "The Dyno Problem", gym("Basecamp Queen West"), "V4", "Dynamic,Overhang", 4,
                         "Load the legs, look at the target hold, commit fully.", now - 15 * day)
        let sloper = route(ctx, "Sloper Traverse", gym("Joe Rockhead's"), "V6", "Slopers,Overhang", 3,
                           "Hips close to the wall, keep tension through the toes.", now - 10 * day)
        let quiet = route(ctx, "Quiet Feet", gym("Boulderz Etobicoke"), "V3", "Slab,Crimps", 5,
                          "Silent feet drill: place each foot once.", now - 6 * day)

        attempt(ctx, pink, false, "Fell at the crux", 18_000, now - 12 * day)
        attempt(ctx, pink, true, "Sent it!", 22_000, now - 2 * day)
        attempt(ctx, dyno, false, "Short on the dyno", 9_000, now - 4 * day)
        attempt(ctx, sloper, false, "Slipped off the second sloper", 25_000, now - 3 * day)
        attempt(ctx, quiet, true, "Clean send", 31_000, now - 1 * day)

        try? ctx.save()
    }

    @MainActor
    private static func route(_ ctx: ModelContext, _ name: String, _ gym: Gym?, _ grade: String, _ tags: String,
                              _ rating: Int, _ notes: String, _ createdAt: Date) -> Route {
        let r = Route(name: name, gym: gym, grade: grade, tags: tags, rating: rating, notes: notes, createdAt: createdAt)
        ctx.insert(r)
        return r
    }

    @MainActor
    private static func attempt(_ ctx: ModelContext, _ route: Route, _ sent: Bool, _ note: String,
                                _ durationMs: Int, _ createdAt: Date) {
        let a = Attempt(sent: sent, note: note, durationMs: durationMs, videoFileName: nil, source: "Logged",
                        createdAt: createdAt)
        ctx.insert(a)
        a.route = route
    }

    // Weekday numbers: 1 = Sunday, 2 = Monday, 3 = Tuesday, 4 = Wednesday, 5 = Thursday, 6 = Friday, 7 = Saturday
    private static func makeGyms() -> [Gym] {
        [
            Gym(sortOrder: 0, name: "The Rock Oasis", chipLabel: "Rock Oasis", area: "Leslieville",
                address: "204-388 Carlaw Ave, Toronto, ON", lat: 43.6655, lon: -79.3407,
                types: "Bouldering · Top rope · Lead · Auto-belay · Speed", dayPass: "$28",
                weekdayOpen: 9.0, weekdayClose: 23.0, weekendOpen: 9.0, weekendClose: 22.0),
            Gym(sortOrder: 1, name: "Basecamp Bloor West", chipLabel: "Basecamp Bloor", area: "Bloor West",
                address: "677 Bloor St W, Toronto, ON", lat: 43.6644, lon: -79.4176,
                types: "Bouldering · Top rope · Lead · Auto-belay", dayPass: "$28",
                weekdayOpen: 10.0, weekdayClose: 23.0, weekendOpen: 10.0, weekendClose: 22.0,
                dayOverrides: "3:7.0-23.0;5:7.0-23.0"),
            Gym(sortOrder: 2, name: "Basecamp Queen West", chipLabel: "Basecamp Queen W", area: "Queen West",
                address: "186 Spadina Ave, Toronto, ON", lat: 43.6497, lon: -79.3967,
                types: "Bouldering", dayPass: "$28",
                weekdayOpen: 10.0, weekdayClose: 23.0, weekendOpen: 10.0, weekendClose: 22.0),
            Gym(sortOrder: 3, name: "Joe Rockhead's", chipLabel: "Joe Rockhead's", area: "Liberty Village",
                address: "29 Fraser Ave, Toronto, ON", lat: 43.6380, lon: -79.4256,
                types: "Bouldering · Top rope · Lead · Auto-belay", dayPass: "$28",
                weekdayOpen: 7.0, weekdayClose: 23.0, weekendOpen: 9.0, weekendClose: 22.0),
            Gym(sortOrder: 4, name: "Boulderz Junction", chipLabel: "Boulderz Junction", area: "The Junction",
                address: "1444 Dupont St Unit 16, Toronto, ON", lat: 43.6668, lon: -79.4470,
                types: "Bouldering · Auto-belay", dayPass: "$28",
                weekdayOpen: 9.0, weekdayClose: 23.0, weekendOpen: 9.0, weekendClose: 21.0),
            Gym(sortOrder: 5, name: "Boulderz Etobicoke", chipLabel: "Boulderz Etobicoke", area: "Etobicoke",
                address: "80 The East Mall Unit 9, Etobicoke, ON", lat: 43.6222, lon: -79.5603,
                types: "Bouldering · Top rope · Lead · Auto-belay", dayPass: "$32",
                weekdayOpen: 9.0, weekdayClose: 23.0, weekendOpen: 9.0, weekendClose: 21.0),
            Gym(sortOrder: 6, name: "Rock On Climbing", chipLabel: "Rock On", area: "Canary District",
                address: "474 Front St E, Toronto, ON", lat: 43.6526, lon: -79.3555,
                types: "Bouldering", dayPass: "$24",
                weekdayOpen: 16.0, weekdayClose: 22.0, weekendOpen: 10.0, weekendClose: 20.0),
            Gym(sortOrder: 7, name: "Ethos Climbing", chipLabel: "Ethos", area: "Waterfront",
                address: "128 Queens Quay E, Toronto, ON", lat: 43.6449, lon: -79.3678,
                types: "Bouldering", dayPass: "$30",
                weekdayOpen: 7.5, weekdayClose: 23.0, weekendOpen: 7.5, weekendClose: 22.0,
                dayOverrides: "2:16.0-23.0;3:16.0-23.0"),
            Gym(sortOrder: 8, name: "Toronto Climbing Academy", chipLabel: "Climbing Academy", area: "East York",
                address: "11 Curity Ave Unit 3, Toronto, ON", lat: 43.7069, lon: -79.3090,
                types: "Bouldering · Top rope · Lead · Auto-belay", dayPass: "$31",
                weekdayOpen: 10.0, weekdayClose: 23.0, weekendOpen: 10.0, weekendClose: 20.0),
            Gym(sortOrder: 9, name: "Hogtown Boulders", chipLabel: "Hogtown", area: "Don Mills",
                address: "238 Lesmill Rd Unit A, Toronto, ON", lat: 43.7593, lon: -79.3530,
                types: "Bouldering", dayPass: "$30",
                weekdayOpen: 10.0, weekdayClose: 23.0, weekendOpen: 10.0, weekendClose: 23.0),
            Gym(sortOrder: 10, name: "True North Climbing", chipLabel: "True North", area: "North York",
                address: "75 Carl Hall Rd Unit 14, North York, ON", lat: 43.7488, lon: -79.4703,
                types: "Bouldering · Top rope · Lead · Auto-belay", dayPass: "$30",
                weekdayOpen: 10.0, weekdayClose: 22.0, weekendOpen: 10.0, weekendClose: 22.0),
            Gym(sortOrder: 11, name: "Boulder Parc", chipLabel: "Boulder Parc", area: "Scarborough",
                address: "1415 Morningside Ave Unit 2, Scarborough, ON", lat: 43.8033, lon: -79.2101,
                types: "Bouldering", dayPass: "$29",
                weekdayOpen: 12.0, weekdayClose: 23.0, weekendOpen: 10.0, weekendClose: 20.0)
        ]
    }
}
