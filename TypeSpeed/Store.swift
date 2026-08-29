import Foundation
import os.log

/// Loads and saves `PersistedData` as a single JSON file in Application Support.
/// All disk work happens on a private serial queue; callers hop back to the main
/// actor with the result.
final class Store {
    static let filename = "data.json"

    private let queue = DispatchQueue(label: "com.typespeed.store")
    private let log = Logger(subsystem: "com.typespeed.TypeSpeed", category: "store")
    private let url: URL

    /// Per-minute samples older than this are dropped on save (the graph only
    /// needs the last hour; a day of slack keeps things smooth across restarts).
    private let sampleRetention: TimeInterval = 24 * 60 * 60

    init() {
        let base = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("TypeSpeed", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent(Store.filename)
    }

    var fileURL: URL { url }

    func load(_ completion: @escaping (PersistedData) -> Void) {
        queue.async { [url, log] in
            var data = PersistedData()
            if let raw = try? Data(contentsOf: url) {
                do {
                    data = try JSONDecoder().decode(PersistedData.self, from: raw)
                } catch {
                    log.error("Failed to decode data file: \(error.localizedDescription)")
                }
            }
            DispatchQueue.main.async { completion(data) }
        }
    }

    func save(_ data: PersistedData) {
        queue.async { [url, log, sampleRetention] in
            var trimmed = data
            let cutoff = Date().addingTimeInterval(-sampleRetention).timeIntervalSince1970
            trimmed.samples = trimmed.samples
                .filter { Double($0.minute) >= cutoff }
                .sorted { $0.minute < $1.minute }
            trimmed.days = trimmed.days.sorted { $0.day < $1.day }

            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let raw = try encoder.encode(trimmed)
                try raw.write(to: url, options: .atomic)
            } catch {
                log.error("Failed to write data file: \(error.localizedDescription)")
            }
        }
    }
}
