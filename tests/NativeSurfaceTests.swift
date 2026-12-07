import Foundation

@main struct NativeSurfaceTests {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 1000000)
        assert(FocusSurfaceState.project(start: now, end: now.addingTimeInterval(900), enabled: false, now: now) == .privateDefault)
        assert(FocusSurfaceState.project(start: now, end: now, enabled: true, now: now) == .privateDefault)
        let active = FocusSurfaceState.project(start: now, end: now.addingTimeInterval(900), enabled: true, now: now)
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(active)) as! [String: Any]
        assert(Set(object.keys) == ["start", "end"], "The complete public widget schema contains only two dates")
        let restored = try JSONDecoder().decode(FocusSurfaceState.self, from: JSONEncoder().encode(active))
        assert(restored == active)
        for route: AppRoute in [.home, .resume, .focus(15), .focus(240), .friend("TBL-ABCD"), .table("private_123")] {
            assert(AppRoute.parse(route.url) == route)
        }
        for raw in ["https://invite?code=TBL-ABCD", "sametable://focus?minutes=1", "sametable://focus?minutes=999", "sametable://focus?minutes=25&minutes=90", "sametable://invite?code=TBL-ABCD&extra=1", "sametable://invite?code=whoever", "sametable://user:password@resume", "sametable://table/a/b", "sametable://resume#private", "sametable://table/%2E%2E", "sametable://table/a?join=true"] {
            assert(AppRoute.parse(URL(string: raw)!) == nil, raw)
        }
        let privateWeek = PostcardWeek(finished: 7, minutes: 180)
        let roomOnly = NookPostcard.make(style: NookStyle(decorations: [.fern]), personalWeek: privateWeek)
        let publicObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(roomOnly)) as! [String: Any]
        assert(Set(publicObject.keys) == ["style"], "Room postcards must omit activity by default")
        assert(Set((publicObject["style"] as! [String: Any]).keys) == ["theme", "decorations", "accessory"], "Nested room styles must not gain private metadata")
        let optedIn = NookPostcard.make(style: NookStyle(), personalWeek: privateWeek, includePersonalProgress: true)
        let sharedRoom = NookPostcard.make(style: NookStyle(), personalWeek: nil, includePersonalProgress: true)
        assert(optedIn.week == privateWeek && sharedRoom.week == nil)
        let optedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(optedIn)) as! [String: Any]
        assert(Set(optedObject.keys) == ["style", "week"])
        assert(Set((optedObject["week"] as! [String: Any]).keys) == ["finished", "minutes"])
        assert(PostcardWeek(finished: -1, minutes: -1) == PostcardWeek(finished: 0, minutes: 0))
        print("Postcard default privacy and personal-only opt-in schema passed")
        print("Native surface privacy and reviewed route tests passed")
    }
}
