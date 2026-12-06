import Foundation
import Observation

@Observable
final class FocusJournal {
    private(set) var state = FocusState()
    private(set) var owner = "guest"
    private var loaded = false
    private let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Focus")) {
        self.directory = directory
    }
    private var url: URL { fileURL(for: owner) }
    private func fileURL(for owner: String) -> URL {
        let key = Data(owner.utf8).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "\(key).json")
    }

    func load(owner: String) throws {
        guard !loaded || self.owner != owner else { return }
        // Clear memory before reading another account, including when its journal is unreadable.
        state = FocusState()
        self.owner = owner
        loaded = false
        let restored = try FocusPersistence.read(from: url)
        state = restored
        loaded = true
    }

    func update(_ change: (inout FocusState) throws -> Void) throws {
        guard loaded else { throw CocoaError(.fileReadCorruptFile) }
        var next = state
        try change(&next)
        try FocusPersistence.write(next, to: url)
        state = next
    }

    func delete(owner: String) throws {
        let file = fileURL(for: owner)
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        if self.owner == owner { state = FocusState() }
    }
}
