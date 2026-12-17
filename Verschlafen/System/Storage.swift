import Foundation

extension AlarmEngine {
    static let shared = AlarmEngine(device: AlarmKitDevice(), repository: LocalAlarms())
}

struct LocalAlarms: AlarmRepository {
    private let directory = URL.applicationSupportDirectory.appending(path: "Wecker", directoryHint: .isDirectory)
    private var file: URL { directory.appending(path: "wecker-v1.json") }

    func load() throws -> AlarmBook {
        do {
            return try JSONDecoder().decode(AlarmBook.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return AlarmBook()
        }
    }

    func save(_ book: AlarmBook) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The Stop intent can run on a locked iPhone after its first unlock.
        try JSONEncoder().encode(book).write(
            to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }
}
