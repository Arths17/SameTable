import ActivityKit
import Foundation

nonisolated struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var start: Date; var end: Date }
    var sessionKey: String
}
