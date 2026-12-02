import Foundation

struct SharedStore {
    private let directory: URL

    init() throws {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "NDIAppGroup") as? String,
              let directory = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: group) else {
            throw StreamError.message("App Group 未配置。请为 App 与 Broadcast 两个目标启用相同的 App Group。")
        }
        self.directory = directory
    }

    private func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    func loadConfiguration() throws -> StreamConfiguration {
        let file = url("configuration.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return .init() }
        return try JSONDecoder().decode(StreamConfiguration.self, from: Data(contentsOf: file)).validated()
    }

    func saveConfiguration(_ configuration: StreamConfiguration) throws {
        try JSONEncoder().encode(configuration.validated()).write(to: url("configuration.json"), options: .atomic)
    }

    func readSnapshot() throws -> StreamSnapshot? {
        let file = url("status.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try JSONDecoder().decode(StreamSnapshot.self, from: Data(contentsOf: file))
    }

    func writeSnapshot(_ snapshot: StreamSnapshot) throws {
        try JSONEncoder().encode(snapshot).write(to: url("status.json"), options: .atomic)
    }
}
